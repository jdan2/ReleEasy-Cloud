# Infraestructura como código (Fase 4)

Este directorio contiene la infraestructura como código de ReleEasy Cloud: el rol que
el cliente crea en su cuenta, la infraestructura de la plataforma, las plantillas de
despliegue de las aplicaciones y el pipeline que las aplica.

> **Todo se valida sin desplegar.** Los comandos de este README comprueban que el
> código es correcto (`validate`), pero **no crean recursos en AWS**. Nunca se ejecuta
> `terraform apply` ni se crea un stack de CloudFormation sin confirmación explícita.

## Estructura

```
deploy/
  bootstrap/
    releasy-deploy-role.yaml   # Rol del cliente (CloudFormation, enlace Quick-create)
  platform/                    # Infra de la plataforma (Terraform)
  templates/
    modules/
      network/                 # VPC publica/privada, NAT, rutas (reutilizable)
      frontend/                # S3 privado + CloudFront con OAC (reutilizable)
      backend/                 # EC2 ASG + ALB + ECR + API Gateway opc. (reutilizable)
      observability/           # log group + alarmas CPU/5xx/latencia + SNS (reutilizable)
    angular-static/            # Plantilla: web/SPA Angular (solo front)
    springboot-api/            # Plantilla: API Java (solo backend)
    angular-springboot/        # Plantilla: front + API en un mismo dominio
  pipelines/
    buildspec-build.yml        # construye y publica la imagen del cliente
    buildspec-deploy.yml       # terraform apply de la plantilla + estado del release
    state-machine.asl.json     # definicion canonica de la maquina de estados
  README.md
```

## Pipeline (`pipelines/`)

Los scripts que CodeBuild ejecuta, orquestados por la maquina de estados de la plataforma
(D-33, D-34, D-37 y D-44):

- **`state-machine.asl.json`** (unica copia; `platform/stepfunctions.tf` la carga con
  `templatefile`): `MarkRunning` (release a `RUNNING`) → `HasSourceCode` (sin repositorio se
  salta el build) → `Build` → `Deploy` → `SaveAppUrl` (URL real en la app) → `MarkSucceeded`.
  Cualquier fallo pasa por `MarkFailed`, que escribe `FAILED` con un mensaje que dice que fase
  fallo; solo si el release sigue en `PENDING` o `RUNNING`, asi que no hay releases huerfanos.
  **El estado del release solo lo escribe la maquina de estados**; CodeBuild no toca DynamoDB.
- **`buildspec-build.yml`:** valida la entrada, clona el repositorio en el commit indicado
  (token de GitHub de solo lectura, limitado al repo y valido una hora, en una cabecera que no
  se guarda en `.git/config`), compila **dentro de contenedores Docker sin las credenciales de
  la plataforma** (`node:22` y `maven:3.9-eclipse-temurin-21` de la galeria publica de ECR) y
  construye la imagen. Si hay front, quita los enlaces simbolicos del dist, lo sube a
  `s3://<STATE_BUCKET>/artifacts/<tenant>/<app>/<release>/dist.tgz` y exporta su huella
  (`DIST_SHA256`). Si hay backend, crea el repositorio ECR del cliente si no existe y sube la
  imagen `releasy-<tenant>-<app>:<commit>` (con las credenciales del cliente en un subshell).
- **`buildspec-deploy.yml`:** instala Terraform comprobando su SHA-256, clona las plantillas
  (`RELEASEY_REPO_URL` y `RELEASEY_REPO_BRANCH`), descarga el dist y **comprueba que su huella
  es la que exporto el build**, `terraform init` con estado por app y **bloqueo nativo de S3**
  (`use_lockfile=true`), `apply`, `s3 sync --no-follow-symlinks` del front e invalidacion de
  CloudFront. Exporta `APP_URL`, que la maquina de estados guarda en el release y en la app.
- **Credenciales (D-37, D-44):** cada proyecto tiene su rol. El de build solo puede subir a
  `artifacts/` y asumir `ReleEasyDeployRole` con el External ID; el de deploy lee y escribe
  los estados (`tenants/*`) y lee `artifacts/*`. Terraform asume el rol del cliente en los
  providers `aws`; `s3 sync`, CloudFront y ECR lo asumen en un subshell.

Estos scripts se ejecutan dentro de CodeBuild en AWS; no hay un comando local de
validacion mas alla de comprobar que el YAML/JSON son correctos. El flujo completo solo
corre con el backend en modo `real` y un `apply` real (pendiente, bajo confirmacion).

## Plataforma (`platform/`)

Infraestructura de la cuenta de ReleEasy que soporta los despliegues. Se crea **una sola
vez** (no en cada release):

- **`storage.tf`:** bucket S3 del estado de Terraform (versionado, cifrado, privado) y las
  cuatro tablas DynamoDB (`releasy-users`, `releasy-tenants`, `releasy-apps`,
  `releasy-releases`), con las mismas claves e índices que usa el backend en modo real.
- **`iam.tf`:** un rol por proyecto de CodeBuild (`releasy-codebuild-build` y
  `releasy-codebuild-deploy`; los dos **asumen `ReleEasyDeployRole`** en la cuenta del
  cliente) y el rol de Step Functions, que tambien escribe el estado de los releases.
- **`codebuild.tf`:** proyectos `releasy-build` y `releasy-deploy`.
- **`stepfunctions.tf`:** máquina de estados (definida en `pipelines/state-machine.asl.json`);
  su ARN es el `RELEASY_STATE_MACHINE_ARN` del backend en modo real.
- El bucket de estado solo admite HTTPS y caduca los `artifacts/` (14 días por defecto) y las
  versiones antiguas de los estados (90 días).

```powershell
cd platform
terraform init -backend=false
terraform validate
```

> Al contrario que las plantillas, estos recursos serían permanentes si se aplicaran.
> Mientras tanto, solo se validan (sin `apply`).

## Plantillas de aplicaciones (`templates/`)

Cada plantilla del catálogo del portal tiene aquí su configuración de Terraform. Se
construyen a partir de módulos reutilizables en `templates/modules/`. Cada opción del
formulario del portal es una variable de Terraform.

### `modules/frontend` y plantilla `angular-static`

Front estático: bucket S3 **privado** (versionado y cifrado) servido por CloudFront con
**Origin Access Control** (el bucket nunca es público). Incluye el enrutado SPA (403/404
devuelven `index.html`) y, como opciones del catálogo: WAF (`waf`), alarmas de
errores + SNS por email (`front_alarms`, `notification_email`), RUM (`front_rum`) y
dominio propio con ACM (`custom_domain`, `domain_name`, `acm_certificate_arn`). El módulo
admite además `api_origin_domain` para enrutar `/api/*` al backend; en `angular-static`
queda vacío (lo usará la plantilla combinada).

El módulo usa dos proveedores AWS: la región del cliente y `us-east-1` (obligatoria para
WAF y las métricas de CloudFront).

### Validar (no crea nada)

```powershell
cd templates/angular-static
terraform init -backend=false     # descarga el provider; no toca AWS
terraform validate                # comprueba la configuración
terraform fmt -recursive -check ../..
```

El `backend "s3"` queda vacío a propósito: el pipeline inyecta la clave de estado con
`-backend-config` (`tenants/<tenantId>/<appId>/terraform.tfstate`). Por eso en local se
valida con `-backend=false`.

### Opciones del catálogo → variables de Terraform (D-41)

Cada clave del catálogo (`frontend/src/app/core/templates/template-catalog.ts`) es el
nombre de una variable de la plantilla. La máquina de estados pasa las opciones del
release al deploy en `OPTIONS_JSON`, y `buildspec-deploy.yml` las escribe en
`releasy.auto.tfvars.json`. Se quedan fuera las variables que la plantilla no declara y
las reservadas (`region`, `tenant_role_arn`, `external_id`, `app_name`, `tenant_slug`,
`tags`, `container_image`). **Al añadir una opción al catálogo hay que declarar la
variable con el mismo nombre** en las plantillas que la usan.

### `modules/database`: base de datos opcional (D-42)

RDS for PostgreSQL 16 en las subredes privadas, al que solo llegan las instancias del
backend. Se activa con la opción `database` de `springboot-api` y `angular-springboot`.
Las demás opciones son `db_instance_class`, `db_storage_gb`, `db_multi_az` y
`db_backup_retention_days`.

- Cifrada, con TLS obligatorio (`rds.force_ssl`), copias automáticas, logs de
  PostgreSQL (consultas de más de 1 s) en CloudWatch y alarmas de CPU, espacio y
  conexiones si `backend_alarms` está activo.
- Credenciales en Secrets Manager (`releasy-<cliente>-<app>-db`). Al arrancar, cada
  instancia las lee y las pasa al contenedor como `SPRING_DATASOURCE_URL`,
  `SPRING_DATASOURCE_USERNAME` y `SPRING_DATASOURCE_PASSWORD`. El esquema lo crea la
  app (Flyway o Liquibase).
- Al destruir la app se guarda el snapshot `releasy-<cliente>-<app>-db-final`. Para
  volver a crear una app con el mismo nombre, hay que borrar antes ese snapshot.
- **Requiere la versión actual de `bootstrap/releasy-deploy-role.yaml`**: el cliente
  que conectó su cuenta antes de la D-42 debe actualizar su stack de CloudFormation.

### Plantilla `postgresql`: base de datos independiente (D-43)

Solo crea la red (sin NAT) y el módulo `database` en las subredes **públicas**, con
`publicly_accessible = true` y el puerto 5432 abierto únicamente a `db_allowed_cidr`. No
tiene repositorio: la máquina de estados se salta el build (`HasSourceCode`) y el deploy
solo ejecuta `terraform apply`. La salida `url` es la cadena de conexión sin contraseña;
la contraseña se consulta en Secrets Manager de la cuenta del cliente
(`releasy-<cliente>-<app>-db`).

### `modules/network`, `modules/backend`, `modules/observability` y plantilla `springboot-api`

API Java en **EC2 con Auto Scaling detrás de un ALB** (D-23, D-30), sin orquestador de
contenedores: cada instancia ejecuta un contenedor (`docker run` en el user-data).

- **`network`:** VPC con subredes públicas (ALB) y privadas (instancias) en dos zonas,
  Internet Gateway y NAT (único por defecto para contener coste).
- **`backend`:** ECR (con política de ciclo de vida), rol de instancia, Auto Scaling Group con
  **instance refresh** (rolling + rollback automático; el ASG apunta a la versión concreta del
  launch template para que cada imagen nueva lo dispare) y autoescalado por CPU, y ALB con
  health check en `/actuator/health`. Instancias con IMDSv2 obligatorio, disco cifrado y
  Amazon Linux 2023 estándar; las variables de entorno llegan al contenedor en un env-file
  (D-44). **El ALB nunca queda abierto a internet:**
  - `api_exposure = alb`: CloudFront delante (`cdn.tf`, HTTPS con su certificado). El ALB solo
    admite la lista de prefijos de CloudFront y exige la cabecera `X-Releasy-Origin-Verify`
    con un secreto aleatorio; sin ella responde 403.
  - `api_exposure = api_gateway`: ALB interno, alcanzable solo desde el VPC Link de la
    **HTTP API** (con throttling).

  Opciones: `instance_type`, `min_instances`, `max_instances`, `cpu_target`,
  `detailed_monitoring`, `xray_tracing`, `env_vars`.
- **`observability`:** grupo de logs (retención configurable), SNS por email y alarmas de
  CPU, errores 5xx y latencia p95.

El nombre del grupo de logs se fija en la composición y se comparte entre `backend` y
`observability` para evitar una dependencia circular entre módulos.

Validación idéntica a la anterior:

```powershell
cd templates/springboot-api
terraform init -backend=false
terraform validate
terraform fmt -recursive -check ../..
```

### Plantilla `angular-springboot` (front + API en un dominio)

Combina los módulos `network`, `backend`, `frontend` y `observability`. CloudFront sirve
el front desde S3 y **enruta `/api/*` al ALB del backend** (mismo dominio, sin CORS). CloudFront
habla con el ALB por HTTP (el ALB no tiene certificado) y le añade la cabecera secreta; el ALB
solo admite las IP de CloudFront (D-44, resuelve L-03). El backend usa `api_exposure = alb`
(CloudFront es la puerta pública; API Gateway no se usa en esta plantilla). Reúne las opciones del front y del backend. Se valida igual
(`init -backend=false`, `validate`, `fmt`).

## Bootstrap: rol del cliente (`bootstrap/releasy-deploy-role.yaml`)

Plantilla de CloudFormation que crea el rol `ReleEasyDeployRole` en la cuenta del
cliente (D-18, D-28). El portal la ofrece como enlace *Quick-create*: el cliente abre
su consola de AWS con la plantilla cargada, revisa y pulsa "Crear stack". No instala
ni ejecuta nada.

- **Parámetros:** `PlatformAccountId` (cuenta de la plataforma) y `ExternalId`
  (secreto del cliente, `NoEcho`).
- **Confianza:** solo la cuenta de la plataforma puede asumir el rol, y únicamente si
  presenta el External ID (`sts:ExternalId`).
- **Permisos:** acotados a los servicios de las plantillas (S3, CloudFront, VPC, EC2
  Auto Scaling, ALB, ECR, CloudWatch, SNS, RUM, X-Ray, WAF, Route 53, ACM, API
  Gateway). Incluyen las lecturas completas por servicio (`Get*`/`List*`/`Describe*`)
  que el provider de Terraform hace en cada `apply`/refresh, y las escrituras para
  crear, etiquetar y destruir (`terraform destroy`) los recursos (D-38). Los buckets
  S3, los roles e instance profiles IAM, los repositorios ECR, los topics SNS y las
  alarmas se limitan al prefijo `releasy-*`; los grupos de logs, a `/releasy/*`.
- **Salida:** `RoleArn`, que el cliente pega en el portal para completar la conexión.

### Validar (no crea nada)

```powershell
aws cloudformation validate-template --template-body file://bootstrap/releasy-deploy-role.yaml
```

Comprueba la sintaxis con una llamada de solo lectura a la API de CloudFormation. La
respuesta indica `CAPABILITY_NAMED_IAM`, lo normal al declarar un rol con nombre fijo.

### Publicar la plantilla (la gestiona `platform/`, D-35)

Para que el enlace *Quick-create* funcione, la plantilla debe estar en una URL pública.
`platform/public-templates.tf` crea el bucket `releasy-public-<cuenta>` (lectura pública
solo del prefijo `cloudformation/`) y sube `bootstrap/releasy-deploy-role.yaml`. Tras el
`apply`, `terraform output role_template_url` da la URL, que se configura en el backend
(`RELEASY_AWS_ROLE_TEMPLATE_URL`, propiedad `releasy.aws.role-template-url`). El portal
construye entonces un enlace regional del tipo:

```
https://<region>.console.aws.amazon.com/cloudformation/home?region=<region>#/stacks/quickcreate
  ?templateURL=<URL de la plantilla>
  &stackName=ReleEasy-DeployRole
  &param_PlatformAccountId=<cuenta de la plataforma>
  &param_ExternalId=<External ID del cliente>
```

## Runbook de despliegue

Procedimiento seguido en la primera prueba real (D-39). Solo `angular-static` se probó
de extremo a extremo; `springboot-api`, `angular-springboot` y `postgresql` se han validado con
`terraform validate` y sus bloqueos conocidos están corregidos (D-44), pero falta probarlas en AWS.
Los marcadores `<...>` se sustituyen por valores propios; no se guardan secretos en el repo.

1. **Preparar el perfil AWS.** Crear un usuario IAM de pruebas con clave de acceso y
   configurar un perfil con nombre (no pegar nunca las claves en chats ni en archivos del repo).

   ```powershell
   aws configure --profile releasy
   $env:AWS_PROFILE = "releasy"
   $env:AWS_DEFAULT_REGION = "us-east-1"
   aws sts get-caller-identity   # comprueba la cuenta
   ```

2. **Desplegar la plataforma** (`backend/deploy/platform`). El estado es local: el bucket
   de estado lo crea esta misma configuración, así que no puede guardarse en él. Crear
   `backend_override.tf` (no versionado) y `terraform.tfvars` con los valores de la cuenta.

   ```powershell
   cd backend\deploy\platform
   # backend_override.tf: fuerza el estado local
   #   terraform { backend "local" {} }
   # terraform.tfvars: region, state_bucket_name (releasy-state-<ID_CUENTA>),
   #   releasy_repo_url y releasy_repo_branch (ver variables.tf)
   terraform init
   terraform plan
   terraform apply
   terraform output
   ```

   Si un corte de red interrumpe el `apply`, repetirlo: es idempotente. Las salidas dan el
   ARN de la máquina de estados (`RELEASY_STATE_MACHINE_ARN`) y `role_template_url`
   (`RELEASY_AWS_ROLE_TEMPLATE_URL`).

3. **Arrancar el backend en modo real** con `RELEASY_AWS_MODE=real`, las variables de
   `backend/.env` (ver `.env.example`: JWT, GitHub App, ARN de la máquina de estados, URL de
   la plantilla) y, en el portal, `mockApi: false`.

4. **Crear el stack del rol desde el portal.** En *Conectar AWS* el portal muestra el
   enlace *Quick-create* de CloudFormation. El cliente lo abre en su consola, crea el
   stack `ReleEasy-DeployRole`, copia la salida `RoleArn` y la pega en el portal; el
   backend la valida con `sts:AssumeRole` y el External ID. **Si el stack ya existía**,
   actualizarlo con la plantilla nueva (*Update stack → Replace template*, misma URL): D-42
   y D-44 cambiaron los permisos.

5. **Conectar GitHub y crear la aplicación.** Instalar y autorizar la GitHub App, elegir la
   plantilla, el repositorio y la rama (la plantilla `postgresql` no pide repositorio).
   El repositorio debe cumplir el contrato de la plantilla: `/frontend` con `package-lock.json`,
   `/backend` con Maven y Java 21, puerto 8080 y `/actuator/health`. Al crear la app se lanza el
   release del último commit (Step Functions → `releasy-build` → `releasy-deploy`).

6. **Redesplegar si falla.** En el detalle de la app, botón *Redesplegar*
   (`POST /api/apps/{id}/releases`). Es idempotente por commit: relanza un release `FAILED`,
   pero no uno `PENDING`, `RUNNING` o `SUCCEEDED`. Para ver la causa, revisar los logs de
   CodeBuild (`/aws/codebuild/releasy-build` y `releasy-deploy`).

7. **Comprobar.** El release pasa por `RUNNING` y llega a `SUCCEEDED` en el portal; la
   ejecución de Step Functions termina en verde y la app muestra su URL real (CloudFront,
   API Gateway o la cadena de conexión de PostgreSQL). Con backend: `GET <url>/actuator/health`
   (o `<url>/api/...` en la combinada) responde 200, y el DNS del ALB, llamado directamente,
   no responde (solo admite CloudFront). Las plantillas con backend tardan unos 10 minutos
   (NAT, ALB y arranque de las instancias) y con base de datos, unos 20.

### Limitaciones a tener presentes

Corregidas en D-41 a D-44: las opciones del catálogo llegan a Terraform; el orden de ECR; el
HTTPS de CloudFront hacia el ALB; `RUNNING`, la URL real de la app y los releases huérfanos;
el bloqueo del estado, y el token para repositorios privados. Siguen vigentes:

- **Las pruebas del backend no tienen Docker:** `mvnw verify` se ejecuta dentro de un
  contenedor, así que las pruebas con Testcontainers fallan.
- **Tramo CloudFront → ALB por HTTP:** va cifrado hasta CloudFront, pero de CloudFront al ALB
  viaja por la red de AWS sin TLS. Para cifrarlo hace falta un dominio y un certificado propios.
- **Plantillas desde una rama:** el deploy clona `develop` del repo público. Quien pueda escribir
  en esa rama cambia la infraestructura de todos los clientes; mejor fijar un tag o un commit.
- **Proveedores de Terraform sin lockfile:** `terraform init` descarga la última versión que
  cumple `~> 5.0`; no se versionan los `.terraform.lock.hcl`.
- **Configuración:** la URL de la plantilla del rol va en `RELEASY_AWS_ROLE_TEMPLATE_URL` (con
  `AWS_`); si no, el portal desactiva el botón *Quick-create*.

Observadas en la segunda prueba real (01/12/2026, D-45 y D-46):

- **Plan gratuito de AWS:** RDS rechaza la retención de copias por defecto (7 días) con
  `FreeTierRestrictionError`. En esas cuentas, elegir **1 día** de copias, `db.t4g.micro` y sin
  Multi-AZ.
- **Límite de 5 VPC por región:** cada app con backend (y `postgresql`) crea su propia VPC; con la
  predeterminada, la quinta app falla con `VpcLimitExceeded`. Destruir las apps que no se usen o
  pedir más cupo en *Service Quotas* (también hay 5 IP elásticas, una por NAT).
- **Primer Auto Scaling Group de la cuenta:** AWS crea el rol de servicio
  `AWSServiceRoleForAutoScaling` y lo usa antes de que se propague; Terraform aborta con
  `Access denied`. Basta con **Redesplegar** (pasa una sola vez por cuenta).
- **502 tras el `SUCCEEDED`:** el release termina antes de que el ALB vea sana la instancia nueva;
  durante 1 o 2 minutos la URL responde 502.
- **API en local en modo real con `aws login`:** el SDK de Java necesita el módulo
  `software.amazon.awssdk:signin` (ya en el `pom.xml`). Esas credenciales caducan pronto; para
  operaciones largas (un `destroy` con RDS) exportarlas justo antes:
  `eval "$(aws configure export-credentials --profile releasy --format env)"`.
- **Verificar la conexión con AWS** (`sts:AssumeRole`) no funciona con el usuario **root**: usar un
  usuario IAM.

La lista completa de deuda técnica está en D-39, D-40, D-44 y D-46 (y en la Tabla 17 del TFM).

## Runbook de desmontaje

Orden recomendado para no dejar recursos huérfanos. Ejecutar siempre con el mismo perfil
AWS de la prueba. Los comandos destruyen recursos reales: revisar el `plan` y la cuenta antes.

1. **Destruir cada aplicación** (la que funcionó y la que quedó a medias). Cada app tiene su
   estado en el bucket de la plataforma.

   ```powershell
   cd backend\deploy\templates\angular-static
   terraform init -reconfigure `
     -backend-config="bucket=releasy-state-<ID_CUENTA>" `
     -backend-config="key=tenants/<tenant>/<app>/terraform.tfstate" `
     -backend-config="region=us-east-1"
   terraform destroy `
     -var "app_name=<app>" -var "tenant_slug=<tenant>" -var "region=us-east-1"
   ```

   Si las credenciales locales no son las del rol del cliente, pasar también
   `-var "tenant_role_arn=<ARN_ROL>"` y `-var "external_id=<EXTERNAL_ID>"` (D-37).
   Repetir con la plantilla que corresponda a cada app. En las plantillas con backend hay que
   pasar además `-var "container_image=<cualquier valor>"`, y conviene reutilizar las opciones de
   la app (campo `optionsJson` de la tabla `releasy-apps`) como `releasy.auto.tfvars.json`, con el
   mismo filtro que `buildspec-deploy.yml`, para que la configuración coincida con lo desplegado.

   **Si el `destroy` se interrumpe** (por ejemplo, porque caducan las credenciales mientras se
   borra RDS), Terraform deja el estado en `errored.tfstate` y el bloqueo puesto. Con credenciales
   nuevas:

   ```bash
   LOCK_ID=$(aws s3 cp s3://releasy-state-<ID_CUENTA>/tenants/<tenant>/<app>/terraform.tfstate.tflock - | jq -r .ID)
   terraform state push -lock=false errored.tfstate
   terraform force-unlock -force "$LOCK_ID"
   aws rds wait db-instance-deleted --db-instance-identifier <instancia>   # si se estaba borrando RDS
   terraform destroy ...   # mismos argumentos: solo quedan los recursos pendientes
   ```

   Las apps con base de datos dejan una **instantánea final** (`<instancia>-final`); borrarla con
   `aws rds delete-db-snapshot` si no se necesita.

2. **Borrar el stack de CloudFormation del rol** (`ReleEasy-DeployRole`), desde la consola
   o con `aws cloudformation delete-stack --stack-name ReleEasy-DeployRole`. Debe ir después
   del paso 1, porque Terraform necesita el rol para destruir.

3. **Destruir la plataforma.** Los buckets tienen `force_destroy`, así que se vacían solos.

   ```powershell
   cd backend\deploy\platform
   terraform destroy
   ```

4. **Borrar los grupos de logs** que queden (no los gestiona Terraform).

   ```powershell
   aws logs describe-log-groups --log-group-name-prefix /aws/codebuild/releasy- --query "logGroups[].logGroupName"
   aws logs delete-log-group --log-group-name /aws/codebuild/releasy-build
   aws logs delete-log-group --log-group-name /aws/codebuild/releasy-deploy
   aws logs describe-log-groups --log-group-name-prefix /aws/vendedlogs --query "logGroups[].logGroupName"
   ```

   Revisar también los grupos de Step Functions que aparezcan y borrarlos de la misma forma.

5. **Verificar y cerrar.** Comprobar en la consola (S3, CloudFront, DynamoDB, CodeBuild,
   Step Functions, CloudFormation, IAM, CloudWatch Logs) que no queda nada con el prefijo
   `releasy`. Desactivar y borrar las claves de acceso del usuario IAM de pruebas. Mantener
   un AWS Budget unos días para detectar cargos inesperados.

## Costes y riesgos

- **Coste:** la cuenta de prueba está en el plan gratuito de AWS (lo que limita RDS; ver arriba).
  Cada app con backend cuesta unos 2 o 3 USD al día (NAT ~1, ALB ~0,55, EC2 y, con base de
  datos, RDS ~0,5). La plataforma parada cuesta casi nada
  (DynamoDB bajo demanda; CodeBuild y Step Functions por uso). `angular-static` cuesta
  céntimos (CloudFront incluye 1 TB gratuito de transferencia). WAF tiene cargo mensual
  fijo. El NAT Gateway (~1 USD/día) encarece `springboot-api` y `angular-springboot`.
  Coste real de la prueba: [completar tras revisar Cost Explorer].
- **Claves:** no pegar claves de acceso ni secretos en chats, issues ni commits. Si se
  exponen, desactivarlas y rotarlas de inmediato.
- **Presupuesto:** crear un AWS Budget con aviso por email antes del primer `apply`.
- **Plataforma:** el estado de `platform/` es local; no perder la carpeta antes del
  `destroy`.
