# Infraestructura como código

Este directorio contiene la infraestructura de ReleEasy Cloud: el rol BYOA que instala el
cliente, la plataforma de despliegue, cuatro plantillas de aplicación y sus pipelines.

D-47 se validó en AWS el 2026-12-07 con una aplicación real `angular-static`. La
plataforma se aplicó por etapas debido a DNS intermitente; el estado local se reconcilió
importando recursos ya existentes y se actualizó el stack `ReleEasyDeployRole`. El primer
despliegue creó recursos parciales, pero CloudWatch rechazó el dashboard porque un widget de
métricas agrupaba varios ARN de alarmas sin una fuente reconocida. El commit `522b2a6` separó
una alarma por widget y pasó 22/22 pruebas y 5/5 validaciones. El redespliegue reutilizó los
recursos y el estado parcial, terminó en `SUCCEEDED`, y el enlace del portal abrió el dashboard
real.

La prueba controlada `SetAlarmState` confirmó el recorrido `ALARM` → SNS/email → `OK`. Esto
valida el canal de notificación, no el umbral bajo tráfico real. RUM y X-Ray continúan como
integraciones parciales.

## Estructura

```text
deploy/
  bootstrap/releasy-deploy-role.yaml
  platform/
  pipelines/
    buildspec-build.yml
    buildspec-deploy.yml
    state-machine.asl.json
  templates/
    modules/{network,frontend,backend,observability,database,dashboard}/
    angular-static/
    springboot-api/
    angular-springboot/
    postgresql/
```

## Dashboard y alarmas por aplicación

Las cuatro plantillas crean siempre un único `aws_cloudwatch_dashboard` en la cuenta BYOA.
El nombre es determinista, empieza por `releasy-` y el dashboard pertenece al mismo estado
Terraform que la aplicación. Por tanto, se elimina con el `terraform destroy` de esa aplicación.
El cuerpo se genera con `jsonencode` y omite las capas que no existen.

| Capa | Widgets |
|---|---|
| Siempre | Markdown con aplicación, plantilla, región y URL. |
| Frontend | Requests, 4xx y 5xx de CloudFront y un widget compacto por alarma. Las métricas y alarmas usan `us-east-1` y `Region=Global`. |
| Backend | CPU EC2, instancias en servicio del ASG, peticiones y 4xx/5xx del ALB, latencia p95, un widget compacto por alarma y consulta de logs del contenedor. |
| RDS | CPU, conexiones, espacio libre, latencias, IOPS, un widget compacto por alarma y consulta de logs PostgreSQL. |

Las alarmas opcionales corresponden a los recursos reales:

- frontend: 4xx y 5xx de CloudFront;
- backend: CPU, 5xx objetivo y latencia p95;
- RDS: CPU, espacio libre y conexiones.

Todas tratan la ausencia de datos como no alarmante. Cuando existe un topic, notifican las
transiciones `ALARM` y `OK`. Los topics de CloudFront se crean en `us-east-1`, igual que sus
alarmas globales. Una suscripción por email no recibe avisos hasta que el destinatario confirma
el mensaje enviado por AWS.

RUM y X-Ray siguen siendo integraciones parciales. RUM crea el monitor, pero requiere
instrumentar el frontend. X-Ray prepara daemon y permisos, pero requiere instrumentar Spring
Boot. Prometheus y Grafana quedan fuera del MVP.

Cada raíz publica estos outputs no sensibles y obligatorios para el pipeline:

```text
url
dashboard_name
dashboard_region
```

El pipeline guarda la URL y la referencia del dashboard de forma atómica en la aplicación. La
API construye el enlace HTTPS a la consola regional de CloudWatch. El portal muestra **Abrir
monitorización en AWS** solo cuando la referencia está completa. El usuario debe tener una
sesión abierta en la cuenta AWS indicada. ReleEasy no usa iframe ni consulta CloudWatch para
representar el dashboard.

## Rol BYOA

`bootstrap/releasy-deploy-role.yaml` crea `ReleEasyDeployRole` mediante CloudFormation. Su
confianza exige la cuenta de la plataforma y el External ID del cliente. D-47 añade únicamente
las escrituras necesarias para administrar dashboards `releasy-*`:

```text
cloudwatch:PutDashboard
cloudwatch:DeleteDashboards
```

Las lecturas de CloudWatch ya forman parte de la política de monitorización. Un stack creado
con una versión anterior debe actualizarse antes de desplegar una aplicación D-47. El rol no se
actualiza a sí mismo: lo hace un administrador de la cuenta cliente desde el stack propietario.

## Observabilidad de la plataforma

`platform/observability.tf` administra recursos de la cuenta de la plataforma:

- `/aws/codebuild/releasy-build`;
- `/aws/codebuild/releasy-deploy`;
- `/aws/vendedlogs/states/releasy-deploy`;
- alarma `releasy-deploy-executions-failed` sobre `AWS/States ExecutionsFailed >= 1`;
- topic y suscripción SNS opcionales para fallos del pipeline.

Los tres grupos tienen tags y comparten `platform_log_retention_days`. Los proyectos CodeBuild
referencian los grupos administrados. Step Functions registra nivel `ERROR` con
`include_execution_data=false`, porque la entrada contiene External ID y token efímero de
GitHub. D-47 no habilita X-Ray en Step Functions.

Variables nuevas:

| Variable | Default | Descripción |
|---|---:|---|
| `platform_log_retention_days` | `30` | Retención admitida por CloudWatch Logs para los tres grupos. |
| `platform_alert_email` | `""` | Email opcional. Vacío mantiene la alarma sin topic ni acciones. |

Si se configura `platform_alert_email`, Terraform crea un topic `releasy-platform-alerts`, una
suscripción email y acciones `ALARM`/`OK`. El destinatario debe confirmar la suscripción.

Outputs operativos:

```text
platform_log_groups
deploy_failure_alarm_name
platform_alerts_topic_arn
```

`platform_alerts_topic_arn` vale `""` cuando no se configura correo.

En la validación real se observaron los logs de CodeBuild con 30 días de retención, los logs de
Step Functions en nivel `ERROR` con `include_execution_data=false`, la alarma
`ExecutionsFailed` y el SNS de plataforma. También se comprobó la ejecución principal y la hija
de la misma máquina que parsea `DEPLOY_RESULT_JSON`.

## Contrato del pipeline

Después de `terraform apply`, `buildspec-deploy.yml` obtiene obligatoriamente `url`,
`dashboard_name` y `dashboard_region`. También valida el ID de cuenta. Construye con `jq` y
exporta una única variable `DEPLOY_RESULT_JSON`, sin imprimir su contenido ni incluir
credenciales.

La máquina de estados:

1. valida que CodeBuild devolvió exactamente `DEPLOY_RESULT_JSON`, con valor no vacío y sin un
   segundo elemento exportado;
2. inicia una ejecución hija de la misma máquina que parsea y valida `url`, `dashboardName` y
   `dashboardRegion`; el padre captura tanto JSON malformado como campos ausentes o inválidos y
   sigue `DeployFailed`/`MarkFailed`;
3. guarda en una sola actualización DynamoDB `url`, `dashboardName`, `dashboardRegion` y
   `dashboardAccountId`;
4. marca el release como `SUCCEEDED` después de esa escritura.

La ejecución hija recibe únicamente el resultado no sensible del despliegue. No recibe el
External ID, el token de GitHub ni credenciales. Los datos de ejecución tampoco se incluyen en
CloudWatch Logs.

Un release `FAILED` puede redesplegarse desde el portal. Terraform conserva el estado remoto y,
si el intento anterior alcanzó a crear recursos, el nuevo despliegue los reutiliza y completa en
lugar de empezar desde cero. La prueba real de D-47 confirmó este comportamiento. El diagnóstico
del fallo de CloudWatch también dejó una regla práctica: un widget compacto debe representar una
sola alarma; agrupar varios ARN sin una métrica fuente válida hace que `PutDashboard` rechace el
cuerpo.

## Validación local sin AWS

Desde una copia temporal que excluya `.terraform`, lockfiles, estados, tfvars y overrides:

```powershell
terraform fmt -recursive backend/deploy
terraform -chdir=<copia>/templates/modules/dashboard init -backend=false
terraform -chdir=<copia>/templates/modules/dashboard validate
terraform -chdir=<copia>/templates/modules/dashboard test

terraform -chdir=<copia>/templates/angular-static init -backend=false
terraform -chdir=<copia>/templates/angular-static validate
terraform -chdir=<copia>/templates/angular-static test
# Repetir para springboot-api, angular-springboot y postgresql.

terraform -chdir=<copia>/platform init -backend=false
terraform -chdir=<copia>/platform validate
terraform -chdir=<copia>/platform test
```

También deben parsearse ambos buildspec como YAML y `state-machine.asl.json` como JSON. Estas
comprobaciones no equivalen a un `plan/apply` contra AWS.

## Runbook de rollout local/TFM de D-47

ReleEasy API y el portal se ejecutan localmente. AWS contiene la plataforma, el pipeline y las
aplicaciones. El procedimiento siguiente se utilizó para la validación real y se conserva para
repetirla de forma controlada; no forma parte de la validación estática.

1. **Detener API y portal locales.** Antes de publicar, comprobar manualmente en AWS que no hay
   ejecuciones `RUNNING` de `releasy-deploy` ni builds activos de `releasy-build` o
   `releasy-deploy`. Si hay trabajo activo, esperar a que termine y volver a comprobar.
2. **Revisar los cambios.** Revisar el diff completo y los mensajes de commit propuestos. Los
   commits solo se crean en una interacción posterior y después de la aprobación del usuario.
3. **Publicar manualmente.** El usuario crea los commits aprobados y hace push manual a
   `develop`. Este paso es necesario porque CodeBuild clona `releasy_repo_branch` desde el remoto,
   no desde el checkout local.
4. **Adoptar los log groups CodeBuild existentes, si procede.** En el directorio operativo de
   `platform/`, comprobar primero el estado Terraform y la existencia exacta de cada grupo. Solo
   si el grupo existe en AWS y su dirección no está ya en el estado, importarlo:

   ```powershell
   terraform state list
   terraform import aws_cloudwatch_log_group.codebuild_build /aws/codebuild/releasy-build
   terraform import aws_cloudwatch_log_group.codebuild_deploy /aws/codebuild/releasy-deploy
   ```

   No importar a ciegas. Un grupo inexistente debe aparecer como `create`; uno ya administrado no
   se importa otra vez.
5. **Planificar la plataforma.** Configurar `platform_log_retention_days` y, si se quiere probar
   la alerta del pipeline, `platform_alert_email`. Guardar y revisar manualmente el plan. Los dos
   grupos adoptados solo pueden mostrar `no-op` o `update`; un `delete` o `replace` obliga a parar.
   Revisar también el grupo de Step Functions, `include_execution_data=false`, la alarma y el
   SNS condicional. Solo después ejecutar manualmente el `apply` del plan aprobado.
6. **Confirmar SNS de plataforma.** Si se configuró email, abrir el mensaje de AWS y confirmar la
   suscripción. Con email vacío no existe esta suscripción.
7. **Actualizar una sola cuenta de prueba.** Un administrador de esa cuenta actualiza el stack de
   CloudFormation propietario de `ReleEasyDeployRole` con la plantilla publicada por `platform/`,
   conservando `PlatformAccountId`, `ExternalId` y `RoleName`. Esperar a que el stack termine
   correctamente. D-47 no actualiza otras cuentas en esta prueba local.
8. **Reiniciar API y portal locales** usando la plataforma actualizada.
9. **Crear una aplicación nueva y desechable.** No reutilizar una aplicación existente. Elegir
   una de estas configuraciones coherentes:
   - para probar alarmas y SNS de la aplicación: `front_alarms=true` y un
     `notification_email` real que se confirmará;
   - para probar sin correo: `front_alarms=false` y `notification_email=""`.
10. **Comprobar la evidencia.** Verificar el release `SUCCEEDED`, los outputs `url`,
    `dashboard_name` y `dashboard_region`, el enlace del portal, los widgets aplicables, las
    alarmas, la suscripción SNS si se eligió, los logs CodeBuild y los errores de Step Functions
    sin datos de ejecución.
11. **Destruir manualmente la aplicación desechable.** Abrir exactamente su estado remoto con la
    misma plantilla, variables y opciones. Revisar un `terraform plan -destroy`: debe incluir un
    único dashboard con el nombre esperado y no debe crear ni actualizar recursos. El usuario
    ejecuta el destroy y comprueba que el dashboard desapareció. Las aplicaciones con RDS pueden
    dejar el snapshot final previsto por la plantilla.

El dashboard, las alarmas y los topics de una aplicación pertenecen al estado de esa aplicación.
Los tres log groups, la alarma del pipeline y el SNS opcional pertenecen a `platform/` y solo se
eliminan con el destroy de la plataforma.

Una puesta en producción multi-tenant requeriría coordinar la actualización de todos los roles y
clientes antes de aceptar despliegues con D-47. Esa migración queda fuera del alcance de esta
prueba local/TFM.

## Desmontaje

Para no dejar recursos huérfanos:

1. destruir cada aplicación desde su propio estado; el dashboard se destruye con ella;
2. eliminar snapshots finales de RDS solo si ya no se necesitan;
3. eliminar el stack del rol después de destruir las aplicaciones que dependen de él;
4. destruir `platform/` únicamente si se quiere retirar toda la plataforma; ese estado elimina
   sus tres log groups, la alarma y el SNS opcional;
5. verificar manualmente S3, CloudFront, DynamoDB, CodeBuild, Step Functions, IAM, CloudWatch,
   SNS y RDS.

Revisar siempre el plan, la cuenta y la región antes de cualquier operación destructiva.
