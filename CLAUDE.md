# ReleEasy Cloud: contexto para Claude Code

Trabajo Fin de Máster. Plataforma de autoservicio para que PYMEs desplieguen aplicaciones **en su propia cuenta de AWS** sin gestionar infraestructura. **Se prioriza código claro, organizado y documentado por encima de funcionalidades extra.** La documentación y los comentarios se escriben en español.

## Alcance actual (cambios de alcance del 2026-10-17 y 2026-10-19, D-18 a D-26)

1. El **cliente se registra** en el portal (empresa, email y contraseña) e inicia sesión. Hay dos roles: `CLIENT` y `ADMIN`.
2. **Conecta su cuenta de AWS:** el portal le da un External ID y un enlace *Quick-create* de CloudFormation que crea el rol `ReleEasyDeployRole` (confía en la cuenta de la plataforma y exige el External ID). Después pega el ARN del rol y la plataforma lo verifica con `sts:AssumeRole`. **Ya no se usa AWS Organizations ni `CreateAccount`** (D-18).
3. **Conecta GitHub** instalando la GitHub App de ReleEasy y **autorizándola con su usuario (OAuth)**. Así da acceso de solo lectura a los repos que elige y la app recibe los push. El cliente no crea nada: solo instala y autoriza, y ve ReleEasy en su GitHub, en *Settings → Applications* (D-25, D-26).
4. **Elige una plantilla** del catálogo: Angular, Spring Boot, Angular + Spring Boot o PostgreSQL (esta última sin repositorio, D-43). Rellena su **formulario de componentes opcionales** (observabilidad, WAF, dominio, API Gateway, autoescalado de EC2, variables de entorno…), le **asigna un repositorio y una rama**, e indica su **uso estimado**. Mientras tanto ve el **coste mensual estimado**, separado en AWS y cuota de ReleEasy (D-20, D-22).
5. Al crear la app se despliega el último commit, y después cada **merge a la rama**: el webhook dispara Step Functions + CodeBuild + Terraform en la cuenta del cliente.
6. El cliente ve sus apps, su URL, sus componentes, su coste y sus releases (`PENDING`, `RUNNING`, `SUCCEEDED` o `FAILED`). El **administrador** ve a todos los clientes, sus conexiones y sus apps, en solo lectura.
7. **Base de datos:** RDS PostgreSQL opcional en las plantillas con Spring Boot (D-42) y plantilla independiente `postgresql`, sin repositorio y con acceso por lista de IPs (D-43). Ambas del 2026-11-30; sustituyen a D-19.
8. **Sin ECS Fargate ni SQS** (D-23): el backend Spring Boot corre en EC2 con Auto Scaling detrás de un ALB.
9. **Monitorización nativa D-47:** cada aplicación recibe un dashboard CloudWatch adaptado a sus capas; el portal abre un enlace seguro a la consola AWS. RUM y X-Ray siguen siendo preparatorios, y Prometheus/Grafana quedan fuera del MVP.

## D-47 (validada en AWS el 2026-12-07)

D-47 quedó probada en una cuenta de prueba con una aplicación real `angular-static`. La plataforma se aplicó por etapas debido a DNS intermitente; el estado local se reconcilió importando recursos ya existentes y se actualizó el stack `ReleEasyDeployRole`. El primer despliegue dejó recursos parciales y falló por un widget CloudWatch con varios ARN de alarmas sin fuente reconocida. El commit `522b2a6` separó una alarma por widget, pasó **22/22 pruebas** y **5/5 validaciones**, y el redespliegue reutilizó el estado parcial hasta `SUCCEEDED`. El enlace del portal abrió el dashboard real. Una prueba controlada `SetAlarmState` confirmó el recorrido `ALARM` → SNS/email → `OK`; valida el canal, no el umbral con tráfico. También se comprobaron los logs y la alarma de plataforma, el SNS y la ejecución hija que parsea `DEPLOY_RESULT_JSON`. RUM y X-Ray continúan parciales.

## Estado (actualizado 2026-12-07)

| Pieza | Estado |
|---|---|
| 1. Estructura y dependencias | ✅ |
| 2. Backend | ✅ **Completo y probado en modo real hasta D-47** (**86 pruebas**). Incluye referencia nullable al dashboard, compatibilidad con registros DynamoDB históricos y enlace seguro regional a CloudWatch. Sigue pendiente el webhook con URL pública. |
| 3. Portal | ✅ **Conectado a la API** (`mockApi: false`; el modo demo sigue disponible). El enlace condicional abrió el dashboard real de CloudWatch. **69 pruebas** Vitest. |
| 4. Terraform y pipelines | ✅ D-47 aplicada en AWS: módulo `dashboard`, logs y alarma de plataforma, SNS y transporte de `DEPLOY_RESULT_JSON` mediante ejecución principal e hija. El fix `522b2a6` pasó **22/22 pruebas** y **5/5 validaciones**; el redespliegue real terminó en `SUCCEEDED`. RUM y X-Ray siguen parciales. |
| 5. Documentación | 🟡 Contexto Markdown actualizado con la evidencia real de D-47. La memoria `TFM.docx` no se modifica en esta actualización. |

## Sesión del 2026-12-07 (validación real de D-47; fix `522b2a6`)

- **Plataforma:** el `apply` avanzó por etapas debido a DNS intermitente. Se reconcilió el estado local importando recursos que ya existían en AWS y se actualizó el stack `ReleEasyDeployRole` de la cuenta de prueba.
- **Aplicación:** una aplicación real `angular-static` creó recursos parciales y falló al crear el dashboard. CloudWatch no reconocía la fuente de un widget de métricas que agrupaba varios ARN de alarmas.
- **Corrección:** `522b2a6` separó una alarma por widget. Pasaron **22/22 pruebas** y **5/5 validaciones** de Terraform.
- **Redespliegue:** el botón del portal reutilizó los recursos y el estado parcial; el release terminó en `SUCCEEDED`. El enlace de monitorización abrió el dashboard real con widgets compactos, peticiones y errores de CloudFront y alarmas.
- **Notificaciones:** `SetAlarmState` llevó una alarma de `ALARM` a SNS/email y después a `OK`. Esta prueba confirma el canal; no demuestra que el umbral se active con tráfico real.
- **Plataforma observada:** logs CodeBuild con retención de 30 días, logs de Step Functions en nivel `ERROR` con `include_execution_data=false`, alarma `ExecutionsFailed` y SNS de plataforma. Se observaron la ejecución principal y la hija de la misma máquina que parsea `DEPLOY_RESULT_JSON`.
- **Alcance prudente:** RUM y X-Ray siguen parciales. No se consideran probados los logs de RDS.

## Sesión del 2026-11-30 (commit `f42ed96`, ya en `develop` y `main`)

- **D-41 (L-01 resuelto en código):** las opciones del catálogo llegan a Terraform. Variable = clave del catálogo; `OPTIONS_JSON` → `releasy.auto.tfvars.json`, filtrado de reservadas. Se corrigió además que el Deploy no recibía `COMMIT_SHA`. Los `select` se validan contra sus opciones (portal y API).
- **D-42:** módulo `templates/modules/database` (RDS PostgreSQL 16) y grupo "Base de datos" en `springboot-api` y `angular-springboot`; credenciales en Secrets Manager → `SPRING_DATASOURCE_*`; nueva política `ReleEasy-Database` en el rol del cliente; costes de RDS en el estimador. Pruebas: 58 (portal) y 83 (API).
- **D-43:** plantilla `postgresql` (RDS en subred pública, solo desde `db_allowed_cidr`, TLS obligatorio) **sin repositorio**: `needsRepository(template)` en portal y API, apps con `repository`/`branch` a `null`, `ReleaseLauncher.launchInfrastructure` (release con `commitSha` nulo; a Step Functions se le pasa `"none"`) y estado `Choice` `HasSourceCode` que salta el build. `network` tiene `enable_nat`. Pruebas: 62 (portal) y 87 (API).
- **D-44 (seguridad y plantillas con backend desplegables):**
  - **Bloqueos corregidos:**
    - ECR: lo crea el build y Terraform lo adopta con `import`;
    - CloudFront → ALB: `http-only` con una cabecera secreta, y el ALB solo admite CloudFront;
    - el ASG usa `latest_version` (antes `$Latest` no renovaba las instancias);
    - AMI AL2023 estándar (no *minimal*);
    - nombres de ALB y TG con hash;
    - token de GitHub de solo lectura por repo y release (`GithubGateway.repositoryReadToken`);
    - la máquina de estados escribe `RUNNING`, `SUCCEEDED` con la URL real de la app y `FAILED` (`MarkFailed`, sin huérfanos en `PENDING`);
    - `use_lockfile`;
    - ARN de ACM en el catálogo.
  - **Seguridad:**
    - el código del cliente compila en contenedores sin credenciales;
    - roles separados para build y deploy;
    - huella SHA-256 del dist y sin enlaces simbólicos;
    - `springboot-api` con CloudFront (HTTPS) delante del ALB;
    - `env_vars` por env-file (antes había inyección en el user-data);
    - IMDSv2 y EBS cifrado;
    - SHA-256 de Terraform;
    - rol del cliente sin `route53:*` ni `acm:*`;
    - bucket de estado solo por TLS y con ciclo de vida;
    - `SecurityHeadersPolicy` y límite por IP en el WAF.
  - La máquina de estados tiene **una sola copia**: `platform/stepfunctions.tf` carga `state-machine.asl.json` con `templatefile`.
- **Validado:** `terraform validate` correcto en las 4 plantillas y en `platform/`. Pruebas: **63 (portal) y 79 (API)**. Las cifras anteriores de la API (83 y 87) sumaban informes viejos de `target/`: hay que contar con el directorio limpio.

## Sesión del 2026-12-01 (segunda prueba real; ver D-45 y D-46)

- **AWS real en este Mac:** perfil `releasy` creado con `aws login`. Ojo: se entró como **root**; conviene repetirlo con el usuario IAM (root no puede hacer `sts:AssumeRole`). `backend/.env` está en **modo real** (cuenta `0532…7144`, `us-east-1`, `AWS_PROFILE=releasy`, ARN de la máquina de estados y URL de la plantilla). Arrancar la API sin `mock-fast`. Las credenciales caducan pronto: para operaciones largas, `eval "$(aws configure export-credentials --profile releasy --format env)"` justo antes.
- **La cuenta `0532…7144` es del usuario** (Fabián); está en el **plan gratuito de AWS**. El compañero desplegó ahí la plataforma y el stack `releasy-connection`.
- **Plataforma:** su estado local se copió del PC del compañero a `backend/deploy/platform/` (`terraform.tfstate`, `.backup` y `terraform.tfvars`, todos ignorados), con `backend_override.tf` (estado local). Se aplicó desde este Mac con Terraform 1.16.6 (el compañero usaba 1.11.2): a partir de ahora, aplicar la plataforma desde aquí.
- **Portal en modo real:** se entra con el usuario del cliente «pragka» del compañero (tenant `t-82052b2fe9`, AWS y GitHub conectados; pedirle la contraseña). También existe el cliente «MarmoTesting» de Fabián, sin conectar. Administrador: `admin` y la contraseña de `backend/.env`.
- **Repos de prueba privados** (cuenta `Marmolito`, copia local en `../releasy-demos/`): `releasy-demo-angular`, `releasy-demo-api`, `releasy-demo-fullstack` y `releasy-demo-api-db` (con `/api/db`).
- **Resultados:**
  - `springboot-api`, `angular-springboot` y `springboot-api` con base de datos: `SUCCEEDED`;
  - en el plan gratuito, la base de datos requiere **1 día** de copias;
  - `postgresql`: `VpcLimitExceeded` (límite de 5 VPC).
- **Limpieza:** se destruyeron las 6 apps (195 recursos), la instantánea final y restos antiguos. Quedan la plataforma y el rol. Las apps siguen en el portal: **no redesplegarlas**.
- **Pendiente:**
  - repetir `postgresql` (ahora hay VPC libres) y probar la conexión con TLS y lista de IP (con Docker: `postgres:16` + `psql`);
  - TFM: capturas en los marcadores amarillos «(Imagen: …)», coste real (Cost Explorer) y Figura 3;
  - mejoras opcionales (L-16, L-17, L-19 y oportunidades del 4.2.14);
  - el compañero debe aceptar o rechazar los cambios marcados de los capítulos 1 a 3.

## Dónde retomar (sesión del 2026-11-10)

**Hecho en la última sesión:**
- **Se descargó la rama `develop`** del compañero (21 commits, del 26-10 al 10-11) y se trabaja en ella. Trae la fase 4 completa y la primera prueba real (D-27 a D-39).
- **Revisión de la fase 4 (D-40):** fallos nuevos documentados. El más grave: en `angular-springboot`, CloudFront usa `https-only` hacia un ALB que solo escucha HTTP.
- **TFM, capítulo 4 reescrito** (tablas 5 a 19):
  - nuevos apartados 4.2.8 (IaC de las plantillas), 4.2.9 (plataforma), 4.2.10 (pipeline, con la tabla de credenciales por operación) y 4.2.12 (limitaciones L-01 a L-13);
  - en 4.3, validación estática y prueba real (4.3.3).
  - Quedan en amarillo la **Figura 3** y el **coste real de la prueba** (al final de 4.3.3). Se reactivó `updateFields`, que el Word del compañero había quitado.
- **TFM, capítulos 1 a 3:** 6 cambios con **control de cambios** (autor "Elkin Fabian Marmolejo") y 9 comentarios, **pendientes de que el compañero los acepte o los rechace**:
  - GitHub Flow, GitHub Actions y GitHub Projects, en "Mecanismos de coordinación";
  - la cita de Sridharan en 1.3;
  - "autenticación" pasa a "control de acceso" en 2.2;
  - la Tabla 4 pasa de "implementados" a "previstos".
  - Los comentarios sin cambio de texto están en el objetivo del módulo común, en el tablero Kanban del 3.3 y en el Resumen. No volver a editar esos párrafos hasta que se resuelvan.
- `.env.example`: la URL de la plantilla va en **`RELEASY_AWS_ROLE_TEMPLATE_URL`**; `RELEASY_ROLE_TEMPLATE_URL` no se lee.
- `DEPENDENCIAS.txt`: completadas las secciones 5 (IaC) y 6 (servicios de AWS).

**`.env` para AWS real:** ya aplicado en `backend/.env` el 2026-12-01 (ver la sesión del 2026-12-01). El de `~/Downloads/.env` ya no hace falta.

**Disco:** resuelto (28 GB libres el 2026-11-30).

**Para verlo funcionar en local (modo mock):**
1. **API:** F5 "ReleEasy API (mock)" (lee `backend/.env`: AWS simulado, GitHub real).
2. **Portal:** `npx ng serve`, **en el puerto 4200**, porque la Callback URL de la GitHub App apunta ahí.
3. **Entrar** con `demo@ferreteria-lopez.es` / `demo1234`.
4. **Recorrer el flujo:**
   - conectar GitHub;
   - conectar AWS con cualquier ARN válido (si contiene `fail`, simula un error);
   - crear una app, que se despliega sola (simulado) hasta `SUCCEEDED`;
   - "Redesplegar" relanza el último commit si su release falló.

**Siguientes pasos posibles** (preguntar al usuario por cuál seguir antes de empezar):
1. **Corregir los fallos de D-40:** RUNNING y URL de la app en modo real, release huérfano en `PENDING`, HTTPS de CloudFront hacia el ALB, orden de ECR y `use_lockfile`.
2. **Pasar las opciones del catálogo a Terraform** (L-01), por ejemplo con un `tfvars.json` generado en el deploy.
3. **Modo real en este Mac:** perfil de la CLI con acceso a la cuenta de la plataforma, o una plataforma propia. **Nunca `apply` sin confirmación.**
4. **Webhook de push** con una URL pública (p. ej. smee.io).
5. **Fase 5:** README de puesta en marcha y diagrama de arquitectura (Figura 3 del TFM).
6. **TFM:** actualizar 4.2.11 (estado), 4.2.12 (limitaciones) y 4.3 al cerrar cada cambio.
   - Los capítulos 1 a 3 siguen diciendo que hay GitHub Actions (CI) y que el portal se hace en el Sprint 3. No tocarlos sin que lo pidan los autores; el 4.1.5 ya explica la diferencia.

**Git:**
- Se trabaja en la rama **`develop`**, que sigue a `origin/develop` e incluye todo `main`.
- Los `.docx` se **versionan a propósito** para compartirlos con el compañero; no añadirlos al `.gitignore`.
- El usuario hace el `git push`.

**Al cambiar el catálogo** (`template-catalog.ts`), ejecutar `npm run export:catalog` en `frontend/`, porque la API lee el JSON exportado.

**Git:** la rama `main` está subida a https://github.com/jdan2/ReleEasy-Cloud (repo **público**), con `origin/main` como rama de seguimiento. La cuenta `Marmolito` es colaboradora con permiso de escritura (`gh` autenticado).

**Docker Desktop:** instalado; el usuario tiene que abrirlo (`open -a Docker`) para que arranque el motor.

## Reglas de trabajo

- Trabajar por fases y mostrar un resumen al terminar cada una.
- **No ejecutar nada que cree o modifique recursos reales en AWS** (`terraform apply`, `AssumeRole` contra cuentas reales, creación de la GitHub App o de webhooks) sin confirmación explícita del usuario.
- **Pedir confirmación antes de instalar herramientas globales del sistema.**
- Nunca guardar secretos en el repo: usar variables de entorno, `.env.example` y Secrets Manager en AWS.
- En la raíz solo están `frontend/` y `backend/`, más `DEPENDENCIAS.txt`, `SESION-Y-USUARIOS.md` (dónde se guardan usuarios y sesión), `TFM.docx` y `PLANTILLA.docx` (memoria del TFM y plantilla de UNIR, versionadas para el compañero), `CLAUDE.md`, `.gitignore` y `.vscode/` (D-13).
- **Memoria del TFM:** al terminar cada fase, registrar lo hecho en el capítulo 4 de `TFM.docx` (en español, tono académico). Los capítulos 1 a 3 los escriben los autores: no tocarlos sin que lo pidan. No hay pandoc ni LibreOffice: se edita el XML y se valida con el skill docx.
- Si algo es ambiguo, elegir la opción más simple que cumpla el objetivo y anotarla en `backend/docs/decisiones.md` (siguiente número: **D-48**).
- **Registrar toda dependencia, herramienta, extensión, provider de Terraform o imagen base en `DEPENDENCIAS.txt`** (con versión, ámbito, forma de instalación y fecha) y añadir una línea al historial del final.
- El usuario suele tener su propio `ng serve` en el puerto 4200: hacer las pruebas en otro puerto y no matar su proceso. Excepción: para probar la GitHub App, el portal tiene que estar en el 4200 (Callback URL).

## Entorno (macOS 15.5, Apple Silicon)

- Node 24.22.0 vía nvm (`frontend/.nvmrc`), Angular CLI 22.2.3, OpenJDK 21 (Homebrew `openjdk@21`, con `JAVA_HOME` en `~/.zshrc`), Terraform 1.16.6, AWS CLI 2.38.1, Docker Desktop 4.95.0 y gh 2.102.0.
- En comandos no interactivos, exportar antes:
  `export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"`
  y para Node: `export NVM_DIR="$HOME/.nvm"; . "$NVM_DIR/nvm.sh"; nvm use 24.22.0`.
- Los comandos Bash que se lanzan en paralelo comparten el directorio de trabajo: usar rutas absolutas.

### Arranque en Windows (PC del autor, sesión del 2026-10-26)

Este equipo es Windows, no macOS; el arranque difiere del bloque anterior.
- **JDK 21** en `C:\Users\juand\.jdks\ms-21.0.11` (el `java` por defecto es un 17 que **no compila** el backend). En IntelliJ: *Project Structure* con SDK 21 y, en la run config, **perfil `mock-fast`** (campo *Active profiles* o `SPRING_PROFILES_ACTIVE=mock-fast`); sin ese perfil no se crea el usuario demo y el login da 401. El `.env` lo carga el plugin **EnvFile** (IntelliJ no lo lee solo); en VS Code lo hace el `launch.json`.
- Por terminal: `$env:JAVA_HOME="C:\Users\juand\.jdks\ms-21.0.11"; .\mvnw.cmd test` (62 pruebas en verde).
- **Node 24.22.0** vía nvm-windows; `node -v` debe decir v24 (si no, `nvm use 24.22.0` en una terminal nueva). Angular 22 **rechaza** Node < 22.22.3.
- **PowerShell bloquea `*.ps1`** (ExecutionPolicy): usar `npm.cmd` / `npx.cmd` / `.\mvnw.cmd`, o los binarios de `node_modules\.bin`.
- Si el 8080 queda ocupado tras "detener" en IntelliJ, es un proceso `java` colgado: hay que terminarlo.
- **AWS CLI** instalado (`C:\Program Files\Amazon\AWSCLIV2\aws.exe`), con credenciales configuradas. Sirve para `aws cloudformation validate-template` (solo valida, no crea nada).
- El `.env` del backend está en `backend\.env` y la clave de la GitHub App en `C:\Users\juand\Documents\Maestria\TFM\github-app.pem` (fuera del repo); `RELEASY_GITHUB_PRIVATE_KEY_PATH` apunta ahí.

## Portal: `frontend/`

- Angular 22 con standalone components, zoneless y TS `strict` + `strictTemplates`. Tailwind CSS 4.3.3 (PostCSS) y clases de componente en `src/styles.css` (`.card`, `.btn-primary`, `.form-input`, `.data-table`…). Sin Angular Material (D-06); estilos en CSS (D-16).
- `main.ts` lee `public/config.json` (`{"apiUrl", "mockApi", "githubAppSlug", "githubClientId"}`) antes de arrancar Angular (token `APP_CONFIG`). Ahora está en `mockApi: false`, contra la API. **`mockApi: true`** activa el modo demo (D-17): `core/mock/mock-api.interceptor.ts` responde con `MockBackend`, que guarda el estado en `localStorage` (botón "Restablecer datos" en la franja amarilla).
- Usuarios de demostración: en el modo demo del portal, cliente `demo@ferreteria-lopez.es` / `demo1234` (con AWS y GitHub conectados y 2 apps) y administrador `admin` / `admin`. Contra la API (perfil `mock-fast`), el mismo cliente pero sin conexiones; el administrador sale de `backend/.env`.
- **Contrato de la API (D-21), definido en `core/api/models.ts` y `core/api/releasy-api.service.ts`:**
  - Autenticación: `POST /api/auth/register {companyName,email,password}` y `POST /api/auth/login {email,password}`, que devuelven `Session{token,user{id,email,name,role,tenantId}}`. Después, `Authorization: Bearer <token>`.
  - Cliente:
    - `GET /api/me/tenant` → `Tenant{id,name,email,aws{status,externalId,platformAccountId,roleArn,accountId,connectedAt},github{status,accountLogin,installationId,authorizedBy,connectedAt},appCount,createdAt}`
    - `POST /api/me/aws-connection {roleArn}` y `DELETE` para desconectar
    - `POST /api/me/github-connection {code, installationId?}` (código OAuth de GitHub, D-26) y `DELETE`
    - `GET /api/me/github/repositories` → `[{fullName,description,private,defaultBranch,branches[]}]`
    - `GET` y `POST /api/me/apps` (`{name,templateId,repository,branch,options,usage}`)
  - Catálogo: `GET /api/templates` y `GET /api/templates/{id}`.
  - Administrador: `GET /api/tenants`, `GET /api/tenants/{id}` y `GET /api/tenants/{id}/apps`.
  - App (propietario o admin): `GET /api/apps/{id}`, `GET /api/apps/{id}/releases` y `POST /api/apps/{id}/releases` (redespliegue manual, D-36).
  - `App{id,tenantId,name,templateId,repository,branch,options,usage,url,monitoring,createdAt,updatedAt}`; `monitoring` es nullable y contiene dashboard, región, cuenta y enlace seguro a CloudWatch. Errores en formato ProblemDetail.
- **Plantillas (D-22):** `core/templates/template-catalog.ts` define de forma declarativa las 4 plantillas (la de PostgreSQL, sin repositorio), con grupos de opciones (`toggle`, `select`, `number`, `text` y `keyvalue`, más `visibleWhen`), campos y perfiles de uso. Incluye `validateOptions` (la API lo replica en `TemplateCatalog`, con los mismos mensajes) y `describeOptions`.
- **Costes (D-20):** precios de referencia de eu-west-1 en `core/pricing/aws-prices.ts` y la función pura `estimateMonthlyCost(template, options, usage)` en `core/pricing/cost-estimator.ts`. La cuota simulada es de 9 USD por app y mes.
- Rutas:
  - `/login` y `/register`;
  - `/portal` (inicio con los pasos de configuración y las apps), `/portal/aws`, `/portal/github`, `/portal/github/callback` (Callback URL de la GitHub App: comprueba el `state` y envía el `code`), `/portal/templates`, `/portal/templates/:templateId/new` (formulario + coste en vivo) y `/portal/apps/:appId`;
  - `/admin`, `/admin/tenants/:tenantId` y `/admin/apps/:appId`;
  - protegidas con `roleGuard`.
- Pruebas: `npx ng test --watch=false` (53). El catálogo se exporta a la API con `npm run export:catalog` (D-25). Arranque: `cd frontend && npx ng serve`.

## Backend (`backend/`): nuevo alcance hecho, probado en modo real

- Java 21, Spring Boot 3.5.16 y AWS SDK v2 2.56.0, con capas `domain`, `application` (servicios y puertos), `infrastructure/entrypoints` (controladores, DTO, seguridad y errores: entrada), `infrastructure/adapters` (aws/dynamodb/github/memory/mock/security: salida) e `infrastructure/config` (D-27). Excepciones comunes en `application/shared`.
- **Modos independientes:**
  - `RELEASY_AWS_MODE=mock|real`: STS, Step Functions y DynamoDB, o memoria. En `real` necesita `RELEASY_STATE_MACHINE_ARN`, `AWS_REGION`, `RELEASY_PLATFORM_ACCOUNT_ID`, `RELEASY_AWS_ROLE_TEMPLATE_URL` y credenciales de la plataforma (`AWS_PROFILE`);
  - `RELEASY_GITHUB_MODE=mock|real`: GitHub App real (`RELEASY_GITHUB_APP_ID`, `_PRIVATE_KEY_PATH`, `_CLIENT_ID` y `_CLIENT_SECRET`; guía en `backend/docs/github-app.md`). Al conectar, el usuario autoriza con OAuth y la API comprueba que la instalación es suya (D-26).
- **Autenticación (D-24):**
  - `POST /api/auth/register|login` devuelven un JWT HS256 (`RELEASY_JWT_SECRET`), con contraseñas en BCrypt.
  - Usuarios en la tabla `releasy-users` (clave: email). El administrador sale de `.env`.
- **Rutas:**
  - `/api/me/*` (`CLIENT`): `tenant`, `aws-connection`, `github-connection`, `github/repositories`, `apps`.
  - `/api/templates`.
  - `/api/tenants/**` (`ADMIN`, solo lectura).
  - `/api/apps/{id}` y `GET`/`POST /releases` (propietario o administrador; si no, 404). El `POST` redespliega el último commit: 409 si ya tiene un release en curso o correcto (D-36).
  - Webhook `POST /api/webhooks/github` (HMAC).
- **Piezas principales:**
  - Puertos: `GithubGateway` (`GithubAppClient` / `MockGithubGateway`), `AwsConnectionVerifier` (`StsAwsConnectionVerifier` / `MockAwsConnectionVerifier`) y `DeploymentOrchestrator`.
  - `ReleaseLauncher` lanza los releases al crear la app (último commit de la rama), desde el webhook y al redesplegar, con idempotencia por commit.
  - `TemplateCatalog` carga `resources/catalog/templates.json` (exportado del portal) y valida igual que el front.
- **Arranque:**
  - F5 "ReleEasy API (mock)", o `cd backend && set -a; source .env; set +a; SPRING_PROFILES_ACTIVE=mock-fast ./mvnw spring-boot:run`.
  - `mock-fast` crea `demo@ferreteria-lopez.es` / `demo1234`.
  - El `.env` necesita `RELEASY_JWT_SECRET`; ver `.env.example`.
- **Pendiente:**
  - webhook de la app con URL pública.

## Fase 4, Terraform y pipelines: `backend/deploy/` (hecha; ver D-28 a D-40 y `backend/deploy/README.md`)

- Terraform >= 1.10, backend S3 (**ojo:** el deploy aún no pasa `use_lockfile=true`; D-40). Variables con descripción y validaciones. Validar con `terraform init -backend=false` y `terraform validate`. **Nunca `apply` sin confirmación.**
- `platform/` (cuenta de la plataforma): bucket de estados (versionado, cifrado y sin acceso público), tablas DynamoDB (`users`, `tenants`, `apps` y `releases`), ECR, CodeBuild (build y deploy), Step Functions e IAM con mínimo privilegio. El rol de CodeBuild asume `ReleEasyDeployRole` **con External ID** en la cuenta del cliente.
- **Plantilla de CloudFormation del rol del cliente** (`releasy-deploy-role.yaml`): parámetros `PlatformAccountId` y `ExternalId`, permisos limitados a los servicios de las plantillas y salida `RoleArn`.
- `templates/`: **tres módulos**, `angular-static`, `springboot-api` y `angular-springboot` (o módulos comunes `frontend` y `backend` compuestos). Cada opción del catálogo es una variable (`enable_waf`, `enable_rum`, `custom_domain`, `api_exposure = alb|api_gateway`, `instance_type`, `min/max_instances`, `cpu_target`, `detailed_monitoring`, `enable_xray`, `log_retention_days`, `env_vars`, `notification_email`…).
  - Requisitos que se mantienen: VPC pública/privada, Auto Scaling Group de EC2 (Docker + imagen de ECR) detrás de un ALB, con *instance refresh* y rollback, health check en `/actuator/health`, S3 privado + CloudFront con OAC y `/api/*` hacia el backend.
  - Outputs: URL, bucket, distribución, Auto Scaling Group y ALB.
- `pipelines/`:
  - `buildspec-build.yml`: clona en el SHA (con el token de instalación de la GitHub App) y construye según la plantilla (`npm ci && ng build` en `/frontend` y/o `./mvnw -B verify` en `/backend`, más la imagen Docker; si no hay Dockerfile, `eclipse-temurin:21-jre`).
  - `buildspec-deploy.yml`: `terraform init` con backend parcial (`tenants/<tenantId>/<appId>/terraform.tfstate`), `plan` y `apply`, sube el front a S3, invalida CloudFront y escribe el estado en DynamoDB, también si falla.
  - `state-machine.asl.json`: build → deploy → estado final, con Catch hacia `Failed`. El estado del release lo escriben los buildspec en DynamoDB; el ASL no escribe nada (un fallo antes de CodeBuild deja el release en `PENDING`; D-40).
  - Credenciales (D-37): el entorno siempre es el de la plataforma; Terraform asume el rol del cliente en el provider (`TF_VAR_tenant_role_arn`/`TF_VAR_external_id`) y la CLI en subshells.
  - Las plantillas se clonan de `develop` del repo público (D-34) y el dist pasa por `s3://<state>/artifacts/...`.

## Fase 5, documentación: `backend/docs/` (pendiente, en español)

- README de puesta en marcha (local en modo mock y en AWS), diagrama de arquitectura en Mermaid y pasos manuales: publicar la plantilla de CloudFormation del rol y guardar los secretos en Secrets Manager. La guía de la GitHub App ya está en `backend/docs/github-app.md`; falta añadirle el webhook.
- Verificación final: todo compila y pasan las pruebas.

## Commits

Terminar los mensajes de commit con:
`Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
