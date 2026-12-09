# Decisiones de diseño

Registro de decisiones tomadas cuando el enunciado era ambiguo o contradictorio. En cada caso se ha elegido la opción más simple que cumple el objetivo del MVP.

## D-01 · Versión de Spring Boot

- **Contexto:** el enunciado pide "Spring Boot 3 (última versión estable)". A fecha de 2026-10-17, la última estable es la 4.1.1 y Spring Initializr ya no ofrece la rama 3.x.
- **Decisión:** usar **Spring Boot 3.5.16**, la última versión de la rama 3.
- **Motivo:** respeta el requisito explícito de "Spring Boot 3" y es compatible con Java 21 y AWS SDK v2. Pasar a Spring Boot 4 obligaría a cambiar los starters y a migrar a Jackson 3, sin aportar nada al MVP.
- **Consecuencia:** la rama 3.5 ya no tiene soporte OSS gratuito. Migrar a la 4.x queda como trabajo futuro.

## D-02 · JDK en la máquina de desarrollo

- **Contexto:** el cask `temurin@21` de Homebrew necesita `sudo` interactivo.
- **Decisión:** usar la fórmula `openjdk@21` de Homebrew, que es equivalente funcionalmente (OpenJDK 21) y no necesita `sudo`.
- **Consecuencia:** la imagen de contenedor sigue usando `eclipse-temurin:21-jre`, como pide el enunciado.

## D-03 · URL "predecible" de la aplicación

- **Contexto:** se pide asignar la URL al crear la aplicación, pero el dominio de CloudFront (`dXXXX.cloudfront.net`) no se conoce hasta el primer `terraform apply`.
- **Decisión:** al crear la aplicación se guarda una URL provisional derivada de sus identificadores. El primer despliegue que termina bien la sustituye por la URL real del output de Terraform.
- **Alternativa descartada:** exigir un dominio propio en Route 53 con certificado ACM. Es más complejo y tiene coste.

## D-04 · Creación asíncrona de la cuenta AWS

- **Contexto:** `CreateAccount` tarda minutos en completarse.
- **Decisión:** `POST /api/tenants` responde enseguida con el cliente en estado `CREATING`. El polling de `DescribeCreateAccountStatus` se hace en segundo plano y deja el estado en `ACTIVE` o `FAILED`.

## D-05 · Persistencia en modo `mock`

- **Decisión:** en modo `mock` se usan repositorios en memoria que implementan las mismas interfaces que los de DynamoDB. Así no hacen falta DynamoDB Local ni Docker para la demo ni para las pruebas.

## D-06 · Estilos del portal: Tailwind CSS en lugar de Angular Material

- **Contexto:** el enunciado permitía Angular Material como librería de componentes. El autor pidió después usar **Tailwind CSS**.
- **Decisión:** el portal usa Tailwind CSS (sin librería de componentes) y se retira Angular Material, que se añadió en la fase 1.

## D-07 · Un único secreto de webhook para toda la plataforma

- **Decisión:** todas las aplicaciones comparten un secreto de webhook, `RELEASY_GITHUB_WEBHOOK_SECRET` (en AWS se guarda en Secrets Manager).
- **Motivo:** es lo más simple que cumple la validación HMAC. Un secreto por aplicación queda como mejora futura.

## D-08 · Solo se registran aplicaciones en clientes con cuenta activa

- **Decisión:** `POST /api/tenants/{id}/apps` responde 409 si la cuenta AWS del cliente no está en `ACTIVE`.
- **Motivo:** sin cuenta no hay `tenant_role_arn` y no se puede desplegar. Así el webhook nunca recibe una aplicación sin destino.

## D-09 · Reenvíos de GitHub

- **Decisión:** si ya existe un release del mismo SHA que no haya fallado, el webhook se ignora. Para reintentar un SHA fallido basta con reenviar el evento desde GitHub.
- **Motivo:** GitHub permite reenviar entregas ("Redeliver") y no deben duplicar despliegues.

## D-10 · Quién escribe el estado del release

- **Modo real:** la API crea el release en `PENDING` y arranca Step Functions (el nombre de la ejecución es el `releaseId`). A partir de ahí, `RUNNING`, `SUCCEEDED` y `FAILED` los escriben la máquina de estados y `buildspec-deploy.yml` directamente en DynamoDB. La API solo marca `FAILED` si no consigue arrancar la ejecución. Así se evitan condiciones de carrera entre la API y el pipeline.
- **Modo mock:** `MockDeploymentOrchestrator` simula esas transiciones a través de `ReleaseService`, que aplica las reglas de `ReleaseStatus`.

## D-11 · Modelo de DynamoDB

| Tabla | Clave de partición | Clave de ordenación | Índices globales |
|---|---|---|---|
| `tenants` | `tenantId` | — (acceso por ID; el listado es un scan, porque la tabla es pequeña) | — |
| `apps` | `appId` | — | `tenantId-index` (PK `tenantId`), `repository-index` (PK `repository`) |
| `releases` | `appId` | `releaseId` (empieza por la fecha, así que se ordena cronológicamente) | — |

## D-12 · Disparadores de la demo en modo mock

- Un email con `+fail` (p. ej. `demo+fail@acme.es`) hace que la creación de la cuenta termine en `FAILED`.
- Un mensaje de commit con `[fail]` hace que el release termine en `FAILED`.
- El perfil `mock-fast` (`SPRING_PROFILES_ACTIVE=mock-fast`) acorta los tiempos de la simulación.

## D-13 · Carpeta `.vscode/` en la raíz

- **Contexto:** el enunciado limita la raíz a `frontend/` y `backend/`.
- **Decisión:** se permite además la carpeta oculta `.vscode/`, que es configuración del editor y no código. Contiene la ruta del JDK, el arranque de la API con F5 y las extensiones recomendadas, y no guarda secretos: las variables las lee de `backend/.env`, que no se versiona.

## D-14 · Polling del portal también en reposo

- **Contexto:** el enunciado pide refrescar "cada pocos segundos mientras haya un release en curso". Si solo se hiciera polling en ese caso, un release nuevo disparado por un webhook no aparecería hasta recargar la página.
- **Decisión:** el detalle de la aplicación refresca cada **3 s** si hay un release `PENDING` o `RUNNING`, cada **15 s** en reposo, y tiene un botón "Actualizar". Las pantallas de clientes refrescan cada 3 s solo mientras alguna cuenta está en `CREATING`.

## D-15 · Login del portal y almacenamiento de credenciales

- **Decisión:** el portal tiene un formulario de login que comprueba las credenciales con una petición real a la API. Guarda `usuario:contraseña` en Base64 en `sessionStorage` (se borra al cerrar la pestaña). Un interceptor añade la cabecera `Authorization` solo a las peticiones dirigidas a la API, y un 401 cierra la sesión.
- **Motivo:** es lo mínimo compatible con el HTTP Basic del MVP. Un proveedor de identidad (p. ej. Cognito) queda como trabajo futuro.

## D-16 · CSS en lugar de SCSS en el portal

- **Decisión:** los estilos globales están en `src/styles.css`. Los componentes usan utilidades de Tailwind en las plantillas y, para patrones repetidos, clases de componente definidas con `@apply`.
- **Motivo:** Tailwind CSS 4 se integra como plugin de PostCSS (`.postcssrc.json`) e importa con `@import 'tailwindcss'` desde CSS; SCSS no aporta nada aquí.

## D-17 · Modo demo del portal sin backend (`mockApi`)

- **Contexto:** el autor quiere enseñar el portal sin arrancar la API.
- **Decisión:** `config.json` admite `"mockApi": true`. Con ese valor, `mockApiInterceptor` responde a las llamadas a la API con `MockBackend`, que guarda los datos en memoria y aplica las mismas reglas y estados que el modo mock del backend. Además:
  - se acepta cualquier usuario y contraseña;
  - una franja amarilla avisa de que el modo demo está activo;
  - el detalle de la aplicación muestra un botón "Simular merge", en lugar de depender de GitHub.
- **Uso:** está activado mientras se revisa el front. Para usar la API real hay que poner `"mockApi": false` en `config.json`, sin recompilar. En los despliegues reales debe estar siempre en `false`.

---

# Cambio de alcance (2026-10-17): vista de cliente, cuenta AWS propia y plantillas configurables

## D-18 · El cliente usa su propia cuenta de AWS (sustituye a AWS Organizations)

- **Contexto:** el enunciado original creaba una cuenta miembro por cliente con `organizations:CreateAccount`. Tiene inconvenientes:
  - la cuota de cuentas por organización es baja por defecto y ampliarla requiere una revisión manual de AWS;
  - cerrar una cuenta tarda 90 días y hay límites de cierre;
  - la factura de todos los clientes llega a la plataforma, que tendría que refacturarla.
- **Decisión:** cada cliente conecta **su propia cuenta de AWS**:
  1. el portal le da un **External ID** único y un enlace *Quick-create* de CloudFormation;
  2. el stack crea en la cuenta del cliente el rol `ReleEasyDeployRole`, que confía en la cuenta de la plataforma y exige ese External ID;
  3. el cliente pega el ARN del rol y la plataforma lo verifica con `sts:AssumeRole`.
- **Por qué no claves de acceso:** las *access keys* son credenciales de larga duración. El rol con External ID es el patrón estándar (Datadog, Spacelift…): la plataforma solo obtiene credenciales temporales y el cliente revoca el acceso borrando el stack. El External ID evita el problema del *confused deputy* (que alguien haga que la plataforma actúe sobre una cuenta ajena).
- **Consecuencias:**
  - desaparecen `CreateAccount`, el polling de la creación de cuentas y el estado `CREATING`; el cliente tiene un estado de conexión `NOT_CONNECTED` o `CONNECTED`;
  - el pipeline asume `ReleEasyDeployRole` (con External ID) en lugar de `OrganizationAccountAccessRole`;
  - AWS factura directamente al cliente, y la plataforma cobra su propia cuota (D-20);
  - **el backend y el Terraform de la fase 2 deben adaptarse** (pendiente en ese momento).

## D-19 · Base de datos fuera del alcance por ahora

- **Decisión:** las plantillas con Spring Boot todavía no gestionan base de datos.
- **Para más adelante:** se añadiría como una opción "con base de datos" de esas plantillas, no como una plantilla aparte. Puede ser RDS PostgreSQL creado por la plataforma o la BD externa del cliente, y en ambos casos la conexión se guarda en Secrets Manager y se inyecta en el contenedor. Las semillas no necesitan coordinación: el repo del cliente incluye migraciones con Flyway o Liquibase, que Spring Boot ejecuta al arrancar.

## D-20 · Estimación de costes y cuota de la plataforma

- **Decisión:**
  - cada plantilla declara qué servicios de AWS crea y cada opción, qué servicios añade;
  - con el **uso estimado** que indica el cliente (visitas, peso de página, peticiones a la API, tamaño de respuesta, mensajes SQS), `core/pricing/cost-estimator.ts` calcula el coste mensual por servicio;
  - el formulario lo recalcula en vivo.
- **Precios:** son precios de referencia bajo demanda de eu-west-1, centralizados en `core/pricing/aws-prices.ts` con su fecha de revisión. Son **aproximados**: no incluyen capa gratuita, impuestos ni descuentos, y se indica al cliente que es una estimación.
- **Precio total:** se muestra separado en "Infraestructura AWS" (lo factura AWS a la cuenta del cliente) y "Cuota ReleEasy" (simulada: 9 USD por app y mes).
- **Supuestos visibles:** unas 10 peticiones por visita, backend 24/7 con el mínimo de contenedores, 1 NAT Gateway, ~1 KB de logs por petición y muestreo de X-Ray del 5 %. Si hay autoescalado, se muestra también el coste máximo.

## D-21 · Roles, registro de clientes y contrato de la API definido por el portal

- **Decisión:**
  - Hay dos roles, `ADMIN` y `CLIENT`, con un único login que lleva a cada uno a su vista (`/admin` o `/portal`).
  - El cliente **se registra solo** (empresa, email y contraseña) y queda sin conexiones.
  - La sesión usa un token *Bearer* opaco, que será un JWT en el backend.
  - El administrador ve a todos los clientes, sus conexiones y sus apps, en solo lectura.
  - **Solo el cliente crea aplicaciones.**
- **Contrato:** las rutas (`/api/auth/*`, `/api/me/*`, `/api/templates`, `/api/tenants/*`, `/api/apps/*`) y los tipos están en `frontend/src/app/core/api/`. De momento solo los implementa el modo demo; el backend se adaptará después.

## D-22 · Plantillas configurables

- **Decisión:** hay tres plantillas, Angular (S3 + CloudFront), Spring Boot (ECS Fargate) y Angular + Spring Boot, definidas de forma declarativa en `core/templates/template-catalog.ts`. Cada una incluye grupos de opciones (interruptores, selectores, números, textos y variables de entorno), campos que dependen de otros (`visibleWhen`), validaciones, campos de uso y perfiles de uso (Bajo, Medio, Alto).
- **Opciones del front:** alarmas 4xx/5xx, CloudWatch RUM, AWS WAF y dominio propio (Route 53 + ACM).
- **Opciones del back:**
  - entrada por ALB o por API Gateway HTTP API (con límite de peticiones; usa VPC Link y Cloud Map y evita el ALB);
  - tamaño y número de contenedores con autoescalado;
  - retención de logs, alarmas, Container Insights y X-Ray;
  - cola SQS con DLQ;
  - variables de entorno.
- **Fase 4:** cada opción se traducirá en una variable de Terraform del módulo de la plantilla (por ejemplo `enable_sqs`).
- **Primer despliegue:** al crear la app se despliega el último commit de la rama (en el modo demo, a los pocos segundos); después, cada merge.

## D-23 · Sin ECS Fargate ni SQS: el backend corre en EC2 con Auto Scaling

- **Fecha:** 2026-10-19.
- **Decisión:**
  - se elimina la opción de **cola SQS** (y el campo de uso "mensajes SQS");
  - el backend Spring Boot deja de usar **ECS Fargate** y pasa a un **Auto Scaling Group de EC2** (tipos `t3.micro` a `t3.large`) en subredes privadas, detrás de un **ALB**. Cada instancia ejecuta con Docker la imagen del backend guardada en ECR.
- **Alternativas descartadas:**
  - App Runner, porque no admite clientes nuevos desde el 30 de abril de 2026;
  - ECS Express Mode, porque también usa Fargate;
  - Lambda + SnapStart, porque obliga a cambiar el código del cliente;
  - Elastic Beanstalk, porque da menos control.
- **Consecuencias:**
  - El ALB existe siempre. Con API Gateway pasa a ser interno y API Gateway (HTTP API + VPC Link) se coloca delante, así que **ya no ahorra el coste del ALB** y desaparece Cloud Map.
  - Los despliegues usan *instance refresh* del ASG, con health check del ALB en `/actuator/health` y vuelta atrás automática (sustituye al *circuit breaker* de ECS).
  - Container Insights se sustituye por la **monitorización detallada de EC2** (métricas cada minuto).
  - Opciones renombradas: `task_size` pasa a ser `instance_type`, y `min_tasks`/`max_tasks` pasan a ser `min_instances`/`max_instances`. Los datos de demostración pasan a `releasy.mock-state.v3`.
- **Sobre la "Transferencia de datos":** solo aparece en la plantilla Spring Boot sin front. Es lo que cobra AWS por los GB que salen hacia internet (las respuestas de la API, a ~0,09 USD/GB); el tráfico de entrada es gratis. En Angular + Spring Boot las respuestas salen por CloudFront, que cobra su propia tarifa por GB, y el tramo del ALB a CloudFront no tiene coste.

## D-24 · Registro, login con JWT y tenant con conexiones AWS y GitHub

- **Fecha:** 2026-10-19.
- **Decisión:** primera pieza del backend con el nuevo alcance.
  - **Usuarios:** `User{id,email,name,role,tenantId,passwordHash}` con contraseña en **BCrypt**.
    - Se guardan en memoria en modo mock y en la tabla DynamoDB **`releasy-users`** en modo real. Su clave es el email normalizado, así que el login es un `GetItem` y la unicidad la garantiza una escritura condicional (`attribute_not_exists`), sin índices secundarios.
    - El **administrador no se guarda**: sus credenciales salen de `RELEASY_ADMIN_USER`/`RELEASY_ADMIN_PASSWORD`.
  - **Sesión:**
    - JWT firmado con **HMAC-SHA256** (`RELEASY_JWT_SECRET`, de al menos 32 caracteres) y válido 12 h (`RELEASY_TOKEN_TTL`).
    - Lleva los claims `sub`, `email`, `name`, `role` y `tenantId`.
    - Se usa `spring-boot-starter-oauth2-resource-server` (Nimbus) para emitirlo y validarlo. No hay refresco de token: al caducar, se vuelve a iniciar sesión.
  - **Rutas:**
    - `POST /api/auth/register` (201) y `POST /api/auth/login` (200) devuelven `Session{token,user}`.
    - `GET /api/me/tenant` (rol `CLIENT`; el cliente sale del token, nunca de la URL).
    - `/api/tenants/**` es solo para `ADMIN`. Se elimina el alta de clientes por el administrador.
  - **Tenant:** pasa a tener `aws{status,externalId,roleArn,accountId,connectedAt}` y `github{status,accountLogin,installationId,connectedAt}`.
    - El External ID es un UUID que se genera al registrarse.
    - `platformAccountId` sale de la configuración (`RELEASY_PLATFORM_ACCOUNT_ID`).
    - Desaparecen `TenantStatus`, `AccountProvisioner`, `AccountCreationPoller` y la dependencia de Organizations.
  - Registrar apps y desplegar exige ahora la **cuenta AWS conectada**. `DeploymentRequest` incluye el `externalId`.
- **Pendiente:**
  - conexión AWS (`AwsConnectionVerifier` con `sts:AssumeRole`) y GitHub (`GithubGateway`);
  - apps con plantillas en `/api/me/apps`;
  - autorización por propietario en `/api/apps/{id}`;
  - recuperación de contraseña.

## D-25 · Login y GitHub reales; AWS y despliegues simulados en la API

- **Fecha:** 2026-10-19.
- **Decisión:** el portal pasa a usar la API (`mockApi: false`) y la simulación se hace **en el backend**, no en el navegador.
  - **Reales:** registro, login, la conexión con GitHub (`RELEASY_GITHUB_MODE=real`) y el catálogo de plantillas con su validación.
  - **Simulados** (`RELEASY_AWS_MODE=mock`): la verificación STS de la cuenta AWS (un ARN con `fail` se rechaza) y los despliegues. El orquestador simulado lleva cada release de `PENDING` a `SUCCEEDED`.
  - El modo de GitHub (`releasy.github.mode`) es **independiente** del de AWS.
- **GitHub App:**
  - **Flujo:**
    1. El portal lleva a `github.com/apps/<slug>/installations/new`.
    2. GitHub vuelve a la *Setup URL* (`/portal/github/callback?installation_id=…`).
    3. El portal envía `POST /api/me/github-connection {installationId}`.
    4. La API comprueba la instalación (`GET /app/installations/{id}`, con el JWT de la app) y guarda la cuenta.
  - **Cliente:** `GithubAppClient`, con el `HttpClient` del JDK.
    - El JWT de la app se firma con RS256 (Nimbus) y vale 9 minutos.
    - Los tokens de instalación (1 h) se guardan en memoria y se renuevan 5 minutos antes de caducar.
    - La clave `.pem` se lee tal como la entrega GitHub (PKCS#1); se convierte a PKCS#8 en código.
  - **Límites:**
    - Se lee una sola página: hasta 100 repositorios y 100 ramas por repositorio.
    - **Limitación de seguridad conocida:** no se comprueba que quien envía el `installation_id` sea quien instaló la app; solo se impide que dos clientes compartan una instalación. Para cerrarlo hay que activar la autorización OAuth durante la instalación y comprobar la instalación con `GET /user/installations`, usando el token del usuario.
  - **Webhook:** desactivado en desarrollo, porque necesita una URL pública. El de push ya existe (`/api/webhooks/github`).
- **Catálogo compartido:**
  - La fuente sigue siendo `template-catalog.ts`. `npm run export:catalog` lo exporta a `backend/src/main/resources/catalog/templates.json`, usando el `esbuild` que ya trae `@angular/build`.
  - La API lo sirve tal cual (`GET /api/templates`). `TemplateCatalog` replica `validateOptions` con los mismos mensajes y descarta las opciones que la plantilla no declara.
  - **Hay que volver a exportarlo cada vez que cambie el catálogo.**
- **Apps:**
  - `App{templateId,options,usage}` sustituye a `plan`; en DynamoDB, las opciones y el uso se guardan como JSON.
  - `POST /api/me/apps` comprueba:
    - que las conexiones AWS y GitHub existen;
    - que la plantilla existe y sus opciones son válidas;
    - que el repositorio y la rama están en la instalación.
  - Después lanza el despliegue del **último commit de la rama** con `ReleaseLauncher`, el mismo que usa el webhook.
  - `/api/apps/{id}` responde 404 a quien no es el propietario ni el administrador.
  - `DeploymentRequest` lleva `templateId` y `options`.
- **Otros cambios:**
  - Los ID de release llevan milisegundos (`r-yyyyMMddHHmmssSSS-…`). Antes, dos releases creados en el mismo segundo se ordenaban al azar.
  - El perfil `mock-fast` crea el cliente `demo@ferreteria-lopez.es` / `demo1234` al arrancar.

## D-26 · Autorización OAuth del usuario al conectar GitHub

- **Fecha:** 2026-10-19.
- **Contexto:** en D-25 la API aceptaba cualquier `installation_id` (limitación conocida). Además, el usuario quiere que el cliente vea en su GitHub que ha autorizado a ReleEasy.
- **Decisión:** la GitHub App se configura con *Request user authorization (OAuth) during installation*.
  - **Vuelta al portal:** al instalar, el cliente también autoriza a ReleEasy con su usuario, y GitHub vuelve a la *Callback URL* (`/portal/github/callback`) con `code`, `installation_id` y `state`.
  - **Comprobación en la API** (`POST /api/me/github-connection {code, installationId?}`):
    1. canjea el `code` (client ID y client secret) por un token del usuario;
    2. con ese token consulta `/user` y `/user/installations`;
    3. **solo acepta una instalación accesible para ese usuario**;
    4. guarda `github.authorizedBy` (quién autorizó).
    - El token del usuario **no se guarda**.
  - Una instalación sigue sin poder pertenecer a dos clientes.
  - **CSRF:** el portal genera un `state` aleatorio (en `sessionStorage`) antes de ir a GitHub, y la página de vuelta lo exige.
  - **App ya instalada:** el cliente puede solo autorizar (`/login/oauth/authorize?client_id=…`). Entonces llega sin `installation_id` y se usa la primera instalación del usuario.
  - **Visibilidad para el cliente:** aparece en GitHub en *Settings → Applications*, tanto en "Installed GitHub Apps" como en "Authorized GitHub Apps".
- **Configuración nueva:**
  - API: `RELEASY_GITHUB_CLIENT_ID` y `RELEASY_GITHUB_CLIENT_SECRET` (el secret es secreto: `.env` o Secrets Manager).
  - Portal: `githubClientId` en `config.json` (es público).
- **Mock:** cualquier código vale. El usuario es `usuario-demo` y el ID de instalación se calcula a partir del código.
- **Resuelve** la limitación de seguridad de D-25.
## D-27 · Reorganización de paquetes: adaptadores de entrada y de salida explícitos
- **Fecha:** 2026-10-25.
- **Contexto:** la arquitectura ya era hexagonal (dominio aislado, puertos en `application/port` y adaptadores en `infrastructure`), pero la separación entre adaptadores **de entrada** (quién llama a la aplicación) y **de salida** (a quién llama la aplicación) no era visible en la estructura de carpetas. Además, tres excepciones transversales estaban sueltas en la raíz de `application`, mientras el resto se agrupaba por feature.
- **Decisión:** reordenar los paquetes para que la frontera entrada/salida sea explícita, siguiendo la convención de la industria (p. ej. el arquetipo de Bancolombia usa `entrypoints`/`adapters`):
  - `web/` → `infrastructure/entrypoints/` (controladores REST, webhook, DTOs, seguridad y manejador de excepciones): son los **adaptadores de entrada** (driving).
  - `infrastructure/{github,aws,dynamodb,memory,mock,security}/` → `infrastructure/adapters/…`: son los **adaptadores de salida** (driven).
  - Las excepciones transversales (`ConflictException`, `InvalidRequestException`, `NotFoundException`) pasan a `application/shared/`, en simetría con `domain/shared`.
  - `infrastructure/config/` **no se mueve**: es wiring de Spring, ni entrada ni salida.
- **Qué NO se cambió, y por qué:**
  - Los **enums** (`Role`, `ReleaseStatus`, `ConnectionStatus`) siguen junto al concepto de dominio al que pertenecen. Agruparlos en un paquete `enums` separaría cada enum de su significado: se organiza por concepto de negocio, no por mecanismo del lenguaje.
  - No se añaden sufijos como `AppModel`/`AppDto`: el paquete ya comunica el rol (`domain/app/App` es el modelo; `…entrypoints/dto/AppResponse` es el DTO).
  - Los casos de uso siguen en `application` (no se mueven a `domain`, a diferencia del arquetipo de Bancolombia): mantener dominio y aplicación separados es más fiel a la distinción entre reglas de negocio y orquestación.
  - No se introducen *mappers* dedicados por frontera: para este tamaño, los métodos `from(...)` en los DTO son suficientes y evitan ceremonia.
- **Verificación:** `./mvnw test` → 62 pruebas en verde, incluida la de integración que levanta el contexto de Spring Boot. No quedaron referencias a los paquetes antiguos.
## D-28 · Bootstrap del rol del cliente con CloudFormation, y el resto con Terraform
- **Fecha:** 2026-10-26.
- **Contexto:** la plataforma despliega la infraestructura del cliente con Terraform asumiendo el rol `ReleEasyDeployRole` en su cuenta (D-18). Pero ese rol tiene que existir antes de poder asumirlo: es un problema de arranque (*bootstrap*). Había que decidir cómo lo crea el cliente.
- **Decisión:** el rol se crea con una plantilla de **CloudFormation** (`backend/deploy/bootstrap/releasy-deploy-role.yaml`), que el portal ofrece como enlace *Quick-create*. El resto de la infraestructura (plataforma y plantillas de aplicaciones) es **Terraform**.
  - **Motivo:** el enlace *Quick-create* de CloudFormation abre la consola del cliente con la plantilla ya cargada; el cliente solo revisa y pulsa "Crear". No instala la CLI, no ejecuta `terraform apply` ni custodia ningún estado. Es coherente con la propuesta de valor ("sin conocimientos de DevOps") y es el patrón habitual de las herramientas BYOA del sector (Datadog, Vanta, etc.). Hacerlo con Terraform obligaría a la PYME a hacer DevOps justo para empezar a no hacerlo.
  - **Alcance de la plantilla:** parámetros `PlatformAccountId` y `ExternalId` (este con `NoEcho`); política de confianza que solo admite a la cuenta de la plataforma y exige el External ID (`sts:ExternalId`); permisos de despliegue agrupados por área (frontend, backend, observabilidad, opcionales e IAM) y acotados a los servicios de las plantillas. Los buckets S3 se limitan al prefijo `releasy-*` y la creación de roles/perfiles IAM al prefijo `releasy-*`. Salida: `RoleArn`, que el cliente pega en el portal.
- **Verificación:** `aws cloudformation validate-template` correcto (solo sintaxis; no crea ningún stack ni recurso, sin coste). AWS informa de que requiere `CAPABILITY_NAMED_IAM`, lo normal al declarar un rol con nombre fijo.
- **Mejora futura:** algunos permisos usan comodines (p. ej. `autoscaling:*`) para no quedarse cortos; cuando se cierren las plantillas de Terraform se conocerá la lista exacta de acciones y podrá afinarse el mínimo privilegio.
- **Relación:** implementa el lado del cliente de D-18; es el primer entregable de la Fase 4 (infraestructura como código).
## D-29 · Plantillas de Terraform por composición de módulos; primera plantilla angular-static
- **Fecha:** 2026-10-26.
- **Contexto:** las tres plantillas del catálogo (`angular-static`, `springboot-api`, `angular-springboot`) comparten piezas (red, front, backend, observabilidad). Había que decidir cómo estructurarlas para no duplicar código.
- **Decisión:** cada plantilla es una composición raíz en `backend/deploy/templates/<plantilla>/` que usa **módulos reutilizables** en `templates/modules/` (`frontend`, y más adelante `network`, `backend`, `observability`). La primera implementada es `angular-static`, que usa solo `modules/frontend`.
  - **Mapeo opción→variable:** cada opción del formulario del portal es una variable de Terraform (`waf`, `front_alarms`, `front_rum`, `custom_domain`/`domain_name`, `notification_email`; desde D-41 el nombre de la variable es la clave del catálogo), de modo que `options{}` del `DeploymentRequest` se traduce directamente a infraestructura.
  - **Frontend:** bucket S3 privado (versionado y cifrado) + CloudFront con **Origin Access Control** (el bucket nunca es público), enrutado SPA (403/404 → `index.html`), y como opcionales WAF, alarmas con SNS por email, RUM y dominio propio con ACM. El módulo admite `api_origin_domain` para enrutar `/api/*` al backend (lo usará la plantilla combinada; en `angular-static` queda vacío).
  - **Dos proveedores AWS:** la región del cliente y `us-east-1`, obligatoria para WAF y las métricas de CloudFront. El módulo lo declara con `configuration_aliases`.
  - **Estado remoto:** el bloque `backend "s3"` se deja vacío; el pipeline inyecta la clave `tenants/<tenantId>/<appId>/terraform.tfstate` con `-backend-config`. En local se valida con `-backend=false`.
- **Verificación:** `terraform init -backend=false` (provider AWS 5.100.0), `terraform validate` → "Success! The configuration is valid.", y `terraform fmt -check` sin cambios. No se ejecutó `apply`; no se creó ningún recurso.
- **Relación:** segundo entregable de la Fase 4, sobre el contrato `DeploymentOrchestrator.DeploymentRequest` ya existente.
## D-30 · Plantilla springboot-api: EC2 con Auto Scaling, ALB, ECR y API Gateway opcional
- **Fecha:** 2026-10-26.
- **Contexto:** la plantilla del backend Java. Se evaluó de nuevo cómo ejecutar el contenedor (reabriendo el debate EC2+ASG vs ECS sobre EC2 vs ECS Fargate).
- **Decisión:** se mantiene la D-23: el backend corre como **un contenedor por instancia EC2 en un Auto Scaling Group detrás de un ALB**, sin orquestador de contenedores. ECS (en cualquiera de sus modos) se descarta porque añade una capa de orquestación que este caso —un contenedor por aplicación— no necesita, y rompería la coherencia con el catálogo, el estimador de costes y la memoria, que hablan de "EC2 Auto Scaling".
- **Estructura (composición de módulos, D-29):** la plantilla `templates/springboot-api` compone tres módulos reutilizables:
  - **`network`:** VPC con subredes públicas (ALB) y privadas (instancias), en 2 zonas, con Internet Gateway y NAT (único por defecto, para contener coste).
  - **`backend`:** ECR, rol de instancia (lectura de ECR, logs, SSM y X-Ray opcional), launch template con user-data que instala Docker, se autentica contra ECR y arranca el contenedor (`docker run`), ASG con **instance refresh** (rolling + rollback automático), autoescalado por CPU (target tracking, solo si `max_instances > min_instances`), ALB con health check en `/actuator/health`, y **API Gateway (HTTP API) opcional** con VPC Link y throttling cuando `api_exposure = api_gateway` (entonces el ALB pasa a interno).
  - **`observability`:** grupo de logs con retención configurable, SNS con aviso por email y alarmas de CPU (ASG), errores 5xx y latencia p95 (ALB).
- **Mapeo opción→variable:** `instance_type`, `min_instances`, `max_instances`, `cpu_target`, `api_exposure`, `api_throttle_rps`, `log_retention_days`, `backend_alarms`, `detailed_monitoring`, `xray_tracing`, `env_vars`, `notification_email` (desde D-41, variable = clave del catálogo).
- **Detalle técnico (dependencia circular):** `backend` necesita el nombre del grupo de logs y `observability` necesita el ASG y el ALB de `backend`. Para no crear un ciclo entre módulos, el **nombre del grupo de logs se fija en la composición** (`local.log_group_name = "/releasy/<prefijo>"`) y se pasa como literal a ambos módulos; así `backend` no depende del recurso que crea `observability`.
- **Verificación:** `terraform init -backend=false` (3 módulos, provider AWS 5.100.0), `terraform validate` → "Success! The configuration is valid.", `terraform fmt` sin cambios pendientes. No se ejecutó `apply`; no se creó ningún recurso.
- **Mejora futura:** los nombres de ALB y target group se truncan a 32 caracteres (límite de AWS); con slugs largos podrían colisionar. Conviene derivar un sufijo corto determinista cuando se afine la plantilla.
## D-31 · Plantilla angular-springboot: front y API en un mismo dominio
- **Fecha:** 2026-10-26.
- **Contexto:** la tercera plantilla del catálogo combina un front Angular y una API Spring Boot. El reto es servir ambos bajo el mismo dominio para evitar CORS.
- **Decisión:** `templates/angular-springboot` **compone los módulos ya existentes** `network`, `backend`, `frontend` y `observability`, sin duplicar código. CloudFront es el punto de entrada público: sirve el front desde S3 y **enruta `/api/*` al ALB del backend** (comportamiento `ordered_cache_behavior` del módulo `frontend`, que recibe `api_origin_domain = module.backend.alb_dns_name`). Así front y API comparten dominio y no hay CORS.
  - En esta plantilla el backend se fuerza a `api_exposure = "alb"`: el punto público es CloudFront hablando con el ALB, por lo que API Gateway no se usa aquí (sí está disponible en `springboot-api`).
  - Reúne las opciones de las dos plantillas base: las del front (`waf`, `front_alarms`, `front_rum`, dominio propio) y las del backend (`instance_type`, `min/max_instances`, `cpu_target`, `log_retention_days`, `backend_alarms`, `detailed_monitoring`, `enable_xray`, `env_vars`), con `notification_email` común.
- **Verificación:** `terraform init -backend=false` (4 módulos, provider AWS 5.100.0), `terraform validate` → "Success! The configuration is valid.", `terraform fmt` sin cambios. No se ejecutó `apply`.
- **Resultado:** con esto quedan **las tres plantillas del catálogo** (`angular-static`, `springboot-api`, `angular-springboot`) escritas y validadas. Pendiente de la Fase 4: infraestructura de la plataforma (`platform/`) y el pipeline (`pipelines/`).
## D-32 · Infraestructura de la plataforma (platform/) en Terraform
- **Fecha:** 2026-10-26.
- **Contexto:** las plantillas describen la infraestructura de las apps del cliente, pero hace falta la infraestructura de la propia plataforma (cuenta de ReleEasy) que ejecuta los despliegues y guarda los datos. Se crea una sola vez.
- **Decisión:** `backend/deploy/platform/` (Terraform) define:
  - **Estado (`storage.tf`):** bucket S3 para el estado de Terraform de las apps (versionado, cifrado con KMS, sin acceso público; clave `tenants/<tenantId>/<appId>/terraform.tfstate`) y las **cuatro tablas DynamoDB** del backend en modo real. Las claves e índices **coinciden exactamente con el modelo del backend** (`infrastructure/adapters/dynamodb`): `users` (partición `email`), `tenants` (partición `tenantId`), `apps` (partición `appId` + GSI `tenantId-index` y `repository-index`) y `releases` (partición `appId` + ordenación `releaseId`). `PAY_PER_REQUEST` y point-in-time recovery.
  - **IAM (`iam.tf`):** rol de CodeBuild que puede escribir logs, leer/escribir el estado en S3, actualizar el estado del release en DynamoDB, autenticarse contra ECR, leer el secreto de la GitHub App y, sobre todo, **asumir `ReleEasyDeployRole`** (`sts:AssumeRole` sobre `arn:aws:iam::*:role/ReleEasyDeployRole`; la confianza real la impone la política del rol del cliente, con cuenta de plataforma + External ID). Rol de Step Functions que solo arranca y vigila CodeBuild.
  - **CodeBuild (`codebuild.tf`):** dos proyectos, `releasy-build` (con `privileged_mode` para construir imágenes Docker) y `releasy-deploy`. Sus buildspec se leen de `../pipelines/` (bloque siguiente).
  - **Step Functions (`stepfunctions.tf`):** máquina de estados `build → deploy → Succeeded`, con `Catch` que lleva a `Failed`. La entrada es el `DeploymentRequest` que envía el backend; cada paso traslada sus campos a CodeBuild como `EnvironmentVariablesOverride`. Su ARN es el `RELEASY_STATE_MACHINE_ARN` del backend en modo real.
- **Verificación:** `terraform init -backend=false` (provider AWS 5.100.0), `terraform validate` → "Success! The configuration is valid.", `terraform fmt` sin cambios. No se ejecutó `apply`.
- **Nota de coste:** a diferencia de las plantillas (que solo existen cuando hay apps), estos recursos serían **permanentes** si se aplicaran. DynamoDB en modo bajo demanda y CodeBuild por uso mantienen el coste en reposo cercano a cero, pero conviene tenerlo presente antes de un `apply` real.
- **Relación:** cierra el lado de la plataforma del flujo BYOA; el backend ya tenía el puerto `StepFunctionsDeploymentOrchestrator` preparado para disparar esta máquina de estados.
## D-33 · Pipelines de build y deploy; cierre de la Fase 4
- **Fecha:** 2026-10-26.
- **Contexto:** faltaban los scripts que la máquina de estados ejecuta en CodeBuild para convertir un release en infraestructura real.
- **Decisión:** `backend/deploy/pipelines/` contiene:
  - **`buildspec-build.yml`:** asume `ReleEasyDeployRole` en la cuenta del cliente (con External ID), clona el repositorio en el `commitSha` con el token de la GitHub App, construye según `templateId` (`npm ci && npm run build` para el front y/o `./mvnw -B verify` para el backend) y, si hay backend, construye la imagen Docker (genera un `Dockerfile` con base `eclipse-temurin:21-jre` si el repo no trae uno) y la publica en el ECR del cliente.
  - **`buildspec-deploy.yml`:** instala Terraform, asume el rol, ejecuta `terraform init` con backend parcial (clave `tenants/<tenantId>/<appId>/terraform.tfstate` en el bucket de la plataforma) y `terraform apply` de la plantilla con las variables del release; sube el front a S3, invalida CloudFront y escribe el estado final del release en DynamoDB. El contrato de atributos (`status`, `url`, `errorMessage`, `updatedAt`; clave `appId`+`releaseId`) coincide con `ReleaseItem`. El estado `FAILED` también se escribe si el apply falla.
  - **`state-machine.asl.json`:** copia canónica en ASL de la definición que `platform/stepfunctions.tf` genera con `jsonencode`.
- **Verificación:** los dos buildspec validan como YAML y el `asl.json` como JSON; `platform/` revalida con `terraform validate` ("Success!") al leer los buildspec reales con `file()`. No se ejecutó `apply`.
- **Limitaciones conocidas (para un `apply` real):**
  1. El backend S3 del estado necesita credenciales de la **plataforma**, mientras que el `provider` del apply usa las credenciales **asumidas** del cliente. En el buildspec se asume el rol antes del `init`; para separarlos limpiamente conviene un bloque `assume_role` en el `provider` (no en las credenciales de proceso) o `AWS_PROFILE` para el backend. Queda anotado para el despliegue real.
  2. El token de la GitHub App (`GITHUB_TOKEN`) debe inyectarse desde Secrets Manager; el proyecto CodeBuild lo tiene preparado pero comentado.
  3. Los nombres de ALB/target group se truncan a 32 caracteres (ver D-30).
- **Estado:** con esto, la **Fase 4 queda completa y validada** (bootstrap, tres plantillas, plataforma y pipelines), sin `apply`. El flujo de extremo a extremo (front → backend → Step Functions → CodeBuild → Terraform en la cuenta del cliente) está escrito; solo falta activar el modo `real` del backend y ejecutar un `apply` controlado para probarlo contra AWS.

## D-34 · Origen de las plantillas y traspaso del dist entre build y deploy
- **Fecha:** 2026-11-07.
- **Contexto:** `releasy-build` y `releasy-deploy` son proyectos CodeBuild `NO_SOURCE` independientes. El deploy no tenía las plantillas (`cd deploy/templates/$TEMPLATE_ID` fallaba) y el `dist` del front construido en el build no llegaba al deploy.
- **Decisión A (plantillas):** el deploy clona el repo público de ReleEasy con `git clone --depth 1` y usa `backend/deploy/templates/$TEMPLATE_ID` del clon (se clona el árbol completo porque las plantillas referencian `../modules/*`). La URL y la rama llegan como variables de entorno del proyecto `releasy-deploy`: `RELEASEY_REPO_URL` (por defecto `https://github.com/jdan2/ReleEasy-Cloud`) y `RELEASEY_REPO_BRANCH` (por defecto `develop`), alimentadas por las variables de plataforma `releasy_repo_url` y `releasy_repo_branch`. Sin secretos.
- **Decisión B (dist):** el build comprime el contenido de `dist/.../browser` en `dist.tgz` y lo sube a `s3://<STATE_BUCKET>/artifacts/<tenantId>/<appId>/<releaseId>/dist.tgz` con credenciales de la plataforma. La clave se calcula una sola vez en la máquina de estados (`States.Format`) y se pasa a ambas fases como `DIST_ARTIFACT_KEY`; cada buildspec trae un valor de respaldo con el mismo formato. El deploy lo descarga en `install` (antes de asumir el rol del cliente), lo extrae en un directorio local y, tras el `apply`, lo sincroniza al bucket del sitio (`aws s3 sync`) e invalida CloudFront. `angular-static` no recibe la ruta del dist por Terraform: su contrato sigue siendo el sync posterior al `apply` (D-33).
- **IAM:** sin cambios funcionales. `releasy-codebuild` ya tiene `s3:GetObject/PutObject/DeleteObject/ListBucket` sobre el bucket de estado y `bucket/*`, lo que cubre `artifacts/*`; el cifrado usa la clave gestionada `aws/s3` de la misma cuenta. Solo se amplió el comentario del statement.
- **Corrección incluida:** `-var="container_image=..."` solo se pasa a plantillas que declaran esa variable (`angular-static` no la declara y el `apply` fallaba). También se evita que la invalidación de CloudFront devuelva código distinto de 0 si no hay distribución.
- **Verificación:** `terraform fmt`, `init -backend=false` y `validate` correctos en `platform/` y en `templates/angular-static`; buildspec parseados como YAML y `state-machine.asl.json` como JSON; nombres de variables revisados entre máquina de estados y ambos buildspec. No se ejecutó `apply`; el cambio en `platform/` es una actualización in-place de los dos proyectos CodeBuild y la máquina de estados.
- **Limitaciones:** el clon sigue la rama, no un commit fijo (las plantillas pueden cambiar entre builds; fijar un tag o commit si se quiere reproducibilidad); los artefactos de `artifacts/` no caducan (pendiente una regla de ciclo de vida); sigue vigente la limitación de D-33 sobre las credenciales del backend S3; con `GITHUB_TOKEN` vacío y repo público, el clone `https://x-access-token:@github.com/...` del build debería funcionar, pero si fallase habría que clonar sin credenciales cuando el token esté vacío.

## D-35 · Plantilla del rol publicada en un bucket público de solo lectura gestionado por platform/

- **Fecha:** 2026-11-07.
- **Contexto:** el enlace *Quick-create* del portal apuntaba a un bucket inexistente (`releasy-public`), por lo que CloudFormation no podía cargar la plantilla.
- **Decisión:** `platform/public-templates.tf` crea el bucket `releasy-public-<cuenta>` (nombre único derivado de la cuenta) y sube `bootstrap/releasy-deploy-role.yaml` como `cloudformation/releasy-deploy-role.yaml`. La política permite `s3:GetObject` a cualquiera **solo** sobre `cloudformation/*`; las ACL siguen bloqueadas y no hay listado. La plantilla no contiene secretos (el External ID es un parámetro `NoEcho`).
- **Portal:** el backend expone `aws.roleTemplateUrl` y `aws.region` en el tenant (propiedad `releasy.aws.role-template-url`, variable `RELEASY_AWS_ROLE_TEMPLATE_URL`, y la región ya existente). El front arma el enlace con la consola regional (`https://<region>.console.aws.amazon.com/cloudformation/home?region=<region>#/stacks/quickcreate`) y, si la URL viene vacía, muestra un aviso en lugar del botón.
- **Coste/riesgo:** un bucket con un único objeto de pocos KB; la exposición pública se limita a una plantilla ya publicada en el repositorio. `force_destroy` permite destruirlo con `terraform destroy`.
- **Verificación:** `terraform fmt` y `validate` correctos; no se ejecutó `apply`. Tests de API y del portal correctos.

## D-36 · Redespliegue manual

- **Fecha:** 2026-11-08.
- **Contexto:** el webhook de GitHub no llega en local y, si el primer despliegue falla (p. ej. `UnknownHostException` al arrancar Step Functions), no había forma de reintentarlo sin hacer un commit nuevo.
- **Decisión:** `POST /api/apps/{id}/releases` (propietario o administrador) lanza el último commit de la rama con `GithubGateway.branchHead` y `ReleaseLauncher.launch`, la misma lógica que el primer despliegue (`AppService.launchHead`). Responde `201` con el `Release` creado. Errores: `404` si la app no es visible, `409` si falta la conexión con AWS o con GitHub, `400` si la rama no tiene commits y `409` si el último commit ya tiene un release en curso o correcto.
- **Idempotencia:** es la de `ReleaseLauncher` (por commit). Un commit con release `FAILED` se puede relanzar; con `PENDING`, `RUNNING` o `SUCCEEDED`, no. Si el despliegue no llega a arrancar, el release se devuelve igualmente (`201`) en estado `FAILED` con su `errorMessage`, y se puede reintentar.
- **Sin `force`:** no se implementa un parámetro para forzar un commit ya desplegado con éxito: rompería la idempotencia compartida con el webhook. Para desplegar otra vez basta un commit nuevo.
- **Portal:** botón "Redesplegar" en el detalle de la app (deshabilitado mientras se envía, con el error de la API y refresco del historial). El modo demo lo simula con `MockBackend.redeploy`.
- **Verificación:** `AppServiceRedeployTest` (8 casos) y `app-detail.page.spec.ts` (2 casos nuevos).

## D-37 · Despliegue entre cuentas AWS: credenciales de plataforma y `assume_role` en el provider

- **Fecha:** 2026-11-09.
- **Contexto:** el deploy exportaba en `pre_build` las credenciales asumidas del cliente para todo el build. `terraform init` usaba entonces esas credenciales contra el backend S3 del bucket de estado (cuenta de la plataforma) y fallaba con 403 en `HeadObject` cuando el cliente está en otra cuenta (plataforma `053214907144`, cliente `082335234303`).
- **Decisión:**
  - El entorno del build conserva **siempre las credenciales de la plataforma** (rol `releasy-codebuild`): backend S3 de Terraform, lectura y escritura de artefactos en el bucket de estado y escritura final en DynamoDB.
  - Terraform asume el rol del cliente **solo en los providers `aws`** con un bloque `assume_role` (`role_arn = var.tenant_role_arn`, `external_id = var.external_id`, `session_name = "releasy-terraform"`), incluido el alias `us_east_1`. Es un `dynamic "assume_role"` que solo se activa si `tenant_role_arn != ""`, así `validate` y los usos locales siguen funcionando. Los módulos heredan los providers de la plantilla, por lo que no cambian.
  - Variables nuevas en las tres plantillas: `tenant_role_arn` y `external_id` (`sensitive`). El buildspec las pasa con `TF_VAR_tenant_role_arn` y `TF_VAR_external_id` (entorno, no `-var`) para que no queden en el log.
  - Los comandos de CLI sobre recursos del cliente (`s3 sync` del front, `cloudfront create-invalidation`, login y push al ECR del build) asumen el rol en un **subshell**; las credenciales asumidas no salen de él.
  - `pre_build` de ambos buildspec solo comprueba que el rol es asumible (falla pronto) y descarta la salida.
- **Multi-cuenta:** funciona con cuentas distintas y también si plataforma y cliente son la misma cuenta.
- **IAM:** sin cambios. `iam.tf` ya permite `sts:AssumeRole` sobre `arn:aws:iam::*:role/ReleEasyDeployRole`; la confianza del rol del cliente (`releasy-deploy-role.yaml`) exige `sts:ExternalId`. No hace falta `sts:TagSession` porque el provider no pasa tags de sesión.
- **Pendiente (orden ECR):** `buildspec-build.yml` empuja la imagen al ECR del cliente antes de que Terraform cree el repositorio (módulo `backend`), así que el primer push de las plantillas con backend puede fallar. No se corrige aquí; hay que crear el repo antes (p. ej. un paso previo de Terraform) o mover el push tras el apply.
- **Verificación:** `terraform fmt -recursive`, `init -backend=false` y `validate` por plantilla; YAML de los buildspec parseable; `bash -n` de los scripts embebidos. No se ejecutó `apply`.

## D-38 · Permisos completos del rol de despliegue: lecturas por servicio y escrituras acotadas

- **Fecha:** 2026-11-10.
- **Contexto:** con el `assume_role` de D-37 funcionando, el `apply` de `angular-static` falló por permisos que la política no enumeraba (`s3:GetBucketAcl`, antes `cloudfront:GetOriginAccessControl` y `SNS:GetTopicAttributes`). El provider `hashicorp/aws` 5.x lee en cada creación y refresh muchos atributos de cada recurso (en S3: ACL, CORS, website, logging, lifecycle, replication, accelerate, request payment, object lock, tags...), así que enumerar lecturas una a una no escala.
- **Decisión:**
  - **Lecturas completas por servicio:** `s3:Get*`/`s3:List*` (solo `releasy-*`), `cloudfront:Get*`/`List*`/`Describe*`, `ec2:Describe*`/`Get*`, `autoscaling:Describe*`, `elasticloadbalancing:Describe*`, `logs:`/`cloudwatch:`/`sns:`/`rum:`/`xray:` `Describe*`/`List*`/`Get*` e `iam:Get*`/`List*` (solo roles e instance profiles `releasy-*`).
  - **Escrituras acotadas:** crear, actualizar, etiquetar y borrar (para `terraform destroy`) solo lo que crean las plantillas. Recurso acotado por prefijo donde el servicio lo admite: S3 `releasy-*`, IAM `role/` e `instance-profile/releasy-*`, ECR `repository/releasy-*`, SNS `releasy-*`, alarmas `alarm:releasy-*` y logs `log-group:/releasy/*`. CloudFront, EC2, Auto Scaling, ELB, RUM y X-Ray quedan en `"*"` (no admiten o no conviene el nivel de recurso). Se quitan `logs:*`, `cloudwatch:*`, `sns:*`, `autoscaling:*`, `elasticloadbalancing:*` y `ecr:*` sobre `"*"`.
  - **Añadidos:** `iam:CreateServiceLinkedRole` limitado por `iam:AWSServiceName` (Auto Scaling, ELB, RUM, API Gateway), lectura de políticas gestionadas de AWS (`arn:aws:iam::aws:policy/*`, para el adjunto de `AmazonSSMManagedInstanceCore`) y `ec2:*NetworkInterface*` para el VPC Link de API Gateway.
  - Sin `*:*` ni `iam:*`. WAF, Route 53, ACM y API Gateway (opcionales) no cambian.
- **Tamaño:** IAM limita a 10 240 caracteres (sin espacios) la suma de políticas inline de un rol. Medido sobre el JSON minificado de los `PolicyDocument`: ~5 200 caracteres en total, así que se mantienen inline (sin `AWS::IAM::ManagedPolicy`).
- **Verificación:** YAML parseado con un loader que soporta `!Ref`/`!Sub`/`!GetAtt`; parámetros `PlatformAccountId`, `ExternalId`, `RoleName` y salida `RoleArn` sin cambios. No se creó ni actualizó ningún stack.
- **Nota:** los clientes con el rol ya creado deben actualizar el stack con la plantilla nueva.

## D-39 · Resultados de la primera prueba real y limitaciones conocidas

- **Fecha:** 2026-11-10.
- **Contexto:** hasta D-38 todo el código de la Fase 4 se había validado solo de forma estática. Esta es la primera prueba contra AWS real.
- **Entorno:** una cuenta AWS de prueba (al final, plataforma y cliente en la misma cuenta), región `us-east-1`, sin free tier. Durante la prueba hubo un rol del cliente en otra cuenta (terminada en `4303`) y la plataforma en la `7144`; ese escenario multi-cuenta permitió detectar el fallo de D-37.
  - **Plataforma** (`backend/deploy/platform`, Terraform con estado local por la dependencia circular con el bucket de estado): 15 recursos (roles IAM de CodeBuild y Step Functions, bucket S3 de estado, 4 tablas DynamoDB bajo demanda, proyectos `releasy-build` y `releasy-deploy`, y la máquina de estados), más el bucket público de solo lectura con la plantilla del rol (D-35). El `apply` se hizo en dos pasadas por un corte DNS intermitente del entorno local.
  - **Conexión BYOA:** el cliente crea el stack de CloudFormation de `ReleEasyDeployRole` (External ID generado por el backend), pega el ARN en el portal y el backend lo valida con `sts:AssumeRole`.
  - **Backend** en modo real (`RELEASY_AWS_MODE=real`, DynamoDB y Step Functions reales), GitHub App real y portal Angular. Repositorio de prueba público (app Angular 21 mínima en `frontend/`, build en `frontend/dist/releasy-demo/browser`) y plantilla `angular-static` (S3 privado + CloudFront con OAC, HTTPS, reescritura 403/404 a `index.html`, alarma 5xx + SNS).
- **Resultado:** el release llegó a `SUCCEEDED` y la URL de CloudFront abre la aplicación de demo.
- **Probado de extremo a extremo:** solo `angular-static`. Las plantillas `springboot-api` y `angular-springboot` **solo se han validado con `terraform validate`**; no se han desplegado.
- **Problemas encontrados y resueltos:**
  - El proyecto `releasy-deploy` es `NO_SOURCE` y no tenía las plantillas: se clona el repo público y el dist del build llega al deploy por el bucket de estado (D-34).
  - No existía "Redesplegar": si el primer release fallaba no había reintento. Se añade `POST /api/apps/{id}/releases` y el botón del portal (D-36).
  - Multi-cuenta: Terraform usaba las credenciales asumidas del cliente para el backend S3 del estado y fallaba con 403. Credenciales de plataforma para estado y artefactos, y `assume_role` en el provider `aws` de las plantillas (D-37).
  - El rol del cliente carecía de lecturas `Get*`/`List*`/`Describe*` que usa el provider (p. ej. `s3:GetBucketAcl`): políticas ampliadas (D-38).
  - El release no pasaba a `FAILED` si fallaba la fase de build: corregido antes de la prueba (commit `6681534`).
  - Cortes DNS intermitentes del entorno local afectaron a Terraform y al backend. No es un defecto del producto.
- **Limitaciones conocidas (deuda técnica):**
  1. Las opciones del catálogo (`enable_waf`, `enable_rum`, `notification_email`, etc.) **no llegan a Terraform**: `buildspec-deploy.yml` solo pasa `app_name`, `tenant_slug`, `region` y `container_image`. WAF, RUM y la suscripción de email no se crean aunque se marquen en el portal.
  2. El módulo `frontend` solo crea la alarma 5xx, aunque la opción se llama 4xx/5xx.
  3. El módulo no expone el ID del monitor RUM ni inyecta el snippet en la aplicación.
  4. El build empuja la imagen a ECR (`releasy-<tenant>-<app>`) antes de que Terraform cree el repositorio (afecta a las plantillas con backend; ver D-37).
  5. El token de instalación de la GitHub App caduca en 1 hora (solo afecta a repos privados; la prueba usó un repo público).
  6. El estado de `platform/` es local.
  7. Las plantillas se clonan de la rama `develop` del repo público (acoplamiento a GitHub; alternativa: empaquetarlas en S3).
  8. El dist no se firma ni se verifica.
  9. El release pasa a `FAILED` sin mensaje detallado (solo "revisa los logs de CodeBuild").
- **Coste:** plataforma parada, cercano a cero (DynamoDB bajo demanda, CodeBuild y Step Functions por uso). `angular-static`: céntimos (CloudFront incluye 1 TB gratuito). WAF tendría un cargo mensual fijo. El NAT Gateway (~1 USD/día) pesa en `springboot-api` y `angular-springboot`. Coste real de la prueba: [completar tras revisar Cost Explorer].
- **Runbooks:** pasos de despliegue y desmontaje en `backend/deploy/README.md`.

## D-40 · Revisión de la Fase 4 y registro en el capítulo 4 del TFM

- **Fecha:** 2026-11-10.
- **Contexto:** tras descargar el trabajo de la rama `develop` (D-27 a D-39), se revisaron el código de la Fase 4 y los `.env` de la prueba real, y se reescribió el capítulo 4 de la memoria del TFM con lo implementado.
- **Limitaciones nuevas** (se suman a las de D-39; en el TFM están numeradas como L-01 a L-13, Tabla 17):
  1. **`angular-springboot`, CloudFront hacia el ALB:** el origen `/api/*` del módulo `frontend` usa `origin_protocol_policy = "https-only"`, pero el ALB del módulo `backend` solo tiene un listener HTTP en el puerto 80. Las peticiones a `/api/*` no llegarían al backend. Solución: `http-only` hacia el ALB con una cabecera secreta que el ALB compruebe, o un listener HTTPS con certificado de ACM.
  2. **En modo real no se pasa por `RUNNING` ni se actualiza la URL de la app.** El pipeline escribe directamente `SUCCEEDED`/`FAILED` en `releasy-releases`; en modo mock ambas cosas las hace `ReleaseService` (`markRunning` y `markSucceeded`, que copia la URL a la app). `APPS_TABLE` se pasa al deploy, pero no se usa. El portal sigue mostrando la URL provisional `*.apps.releasy.local`.
  3. **Releases huérfanos en `PENDING`:** si Step Functions falla antes de arrancar CodeBuild, el estado `Failed` del ASL no escribe nada en DynamoDB.
  4. **Sin bloqueo del estado:** `buildspec-deploy.yml` no pasa `use_lockfile=true` al backend S3; dos releases simultáneos de la misma app podrían pisarse.
  5. **Región:** las apps se despliegan en la región de la plataforma (`AWS_REGION` de CodeBuild) y el estimador usa precios de `eu-west-1`.
  6. **Variables de entorno en el user-data** de las instancias: visibles en la plantilla de lanzamiento; no sirven para secretos.
  7. **Etiquetas del catálogo:** se anuncian alarmas 4xx/5xx (front) y de memoria (backend), pero solo se crean las de 5xx, CPU y latencia.
  8. El catálogo no pide `acm_certificate_arn`, que el dominio propio necesita.
- **Configuración corregida:** `.env.example` traía `RELEASY_ROLE_TEMPLATE_URL`, que la API no lee (la propiedad `releasy.aws.role-template-url` se enlaza con `RELEASY_AWS_ROLE_TEMPLATE_URL`). Con el nombre incorrecto, el portal desactiva el botón *Quick-create*. Se deja solo el nombre correcto. También se eliminó la D-35 duplicada en este registro.
- **TFM:** el capítulo 4 describe la plantilla del rol, los cuatro módulos de Terraform, la plataforma, el pipeline (credenciales por operación, Tabla 15), la prueba real y las limitaciones. Los capítulos 1 a 3 no se tocaron. Siguen diciendo que hay CI con GitHub Actions y que el portal se hace en el Sprint 3, y el 4.1.5 ya explica la diferencia.
- **Verificación:** `./mvnw test` → 70 pruebas en verde; `ng test` → 55 en verde. `terraform validate` no se pudo repetir en esta sesión por falta de espacio en disco (el provider ocupa unos 700 MB); vale la validación de D-29 a D-37.

## D-41 · Las opciones del catálogo llegan a Terraform (L-01)

- **Fecha:** 2026-11-30.
- **Contexto:** el pipeline solo pasaba a Terraform `app_name`, `tenant_slug`, `region` y `container_image`. WAF, RUM, alarmas, dominio, tamaño del autoescalado, etc. se creaban siempre con sus valores por defecto (L-01 del TFM, punto 1 de D-40).
- **Decisión:**
  - **Variable = clave del catálogo.** Se renombran las variables que no coincidían (`angular-static`: `enable_waf`→`waf`, `enable_alarms`→`front_alarms`, `enable_rum`→`front_rum`; plantillas con backend: `enable_xray`→`xray_tracing`). Así el `options{}` que ya se guarda en DynamoDB se pasa sin tabla de traducción.
  - **Transporte:** la máquina de estados pasa al deploy `OPTIONS_JSON` (`States.JsonToString($.options)`), y `buildspec-deploy.yml` lo escribe como `releasy.auto.tfvars.json`.
  - **Filtro en el pipeline:** se conservan solo las variables que declara la plantilla y **nunca las reservadas** (`region`, `tenant_role_arn`, `external_id`, `app_name`, `tenant_slug`, `tags`, `container_image`). Es necesario porque un `*.auto.tfvars.json` tiene más prioridad que `TF_VAR_*`: una opción llamada `tenant_role_arn` sustituiría el rol del cliente. La API ya descarta claves desconocidas (`TemplateCatalog.knownOptions`); el filtro es una segunda barrera.
  - **Los `select` se validan contra sus opciones** en el portal y en la API (antes no se comprobaban). Ahora esos valores llegan a Terraform: sin esta comprobación, una petición manipulada podría pedir cualquier tipo de instancia.
- **Bug corregido de paso:** el paso Deploy de Step Functions no recibía `COMMIT_SHA`, así que la imagen del backend se buscaba en ECR con la etiqueta vacía. Ahora se pasa (`platform/stepfunctions.tf` y `state-machine.asl.json`).
- **Pendiente:** aplicar `terraform apply` de `platform/` para actualizar la máquina de estados, y probarlo en AWS real. `terraform validate` correcto (ver D-42).

## D-42 · Base de datos PostgreSQL (RDS): opción de las plantillas con Spring Boot

- **Fecha:** 2026-11-30.
- **Contexto:** la D-19 dejó la base de datos fuera del alcance y anotó cómo añadirla. Los autores deciden incorporarla: como opción de las plantillas con Spring Boot y, además, como plantilla independiente (D-43).
- **Decisión:**
  - **Motor:** solo Amazon RDS for PostgreSQL 16, clases `db.t4g.micro|small|medium` (Graviton, las más baratas). Se descartan MySQL (duplica pruebas y precios sin valor añadido) y Aurora Serverless v2 (más cara en reposo, peor para un coste predecible).
  - **Catálogo:** grupo "Base de datos" en `springboot-api` y `angular-springboot`, con `database` (activar), `db_instance_class`, `db_storage_gb` (20–1000), `db_multi_az` y `db_backup_retention_days` (1, 7, 14 o 35). Los campos solo se ven y se validan si `database` está activado.
  - **Módulo `templates/modules/database`:** subred privada (el grupo de subredes usa las privadas de `network`); security group que solo acepta el 5432 desde el SG de las instancias del backend; cifrado en reposo; `rds.force_ssl = 1`; registro de las consultas de más de 1 s; logs de PostgreSQL en CloudWatch con la misma retención que los del backend; copias automáticas; almacenamiento gp3 que se amplía solo hasta el doble; **snapshot final al destruir** (borrar la app no borra los datos), y alarmas de CPU, espacio libre y conexiones si `backend_alarms` está activo.
  - **Credenciales:** `random_password` + un secreto propio en Secrets Manager (`releasy-<cliente>-<app>-db`) con `host`, `port`, `dbname`, `username`, `password` y `jdbcUrl`. Al arrancar, cada instancia lee el secreto (su rol solo puede leer ese secreto) y lo escribe en `/etc/releasy/db.env` (permisos 600), que Docker pasa al contenedor como `SPRING_DATASOURCE_URL`, `_USERNAME` y `_PASSWORD`. Las credenciales no aparecen en el user-data ni en la línea de comandos. El esquema lo crea la propia app con Flyway o Liquibase (D-19).
  - **Orden:** la salida `secret_arn` sale de la *versión* del secreto, que se crea después de la instancia de RDS. Así el launch template, y con él las instancias, espera a que la base de datos exista.
  - **Permisos del rol del cliente:** nueva política `ReleEasy-Database` (lecturas de RDS en `*` y escrituras solo en recursos `releasy-*`, secretos `releasy-*` y KMS solo a través de RDS y Secrets Manager), grupo de logs `/aws/rds/instance/releasy-*` y rol vinculado de RDS. **Los clientes ya conectados deben actualizar su stack de CloudFormation** con la nueva versión de la plantilla para poder usar la base de datos.
  - **Coste:** el estimador añade la instancia (por dos si hay Multi-AZ), el almacenamiento, las copias que superan el espacio gratuito, el secreto, los logs y las alarmas.
- **Alternativa descartada: `manage_master_user_password` de RDS.** Con ella la contraseña no pasa por Terraform, pero RDS la rota cada 7 días. La app lee la contraseña al arrancar, así que tras la rotación dejaría de conectar. Habría que cambiar la app del cliente (Spring Cloud AWS o el *AWS Advanced JDBC Wrapper*) y se rompe el contrato "solo Spring Boot estándar".
- **Contrapartida asumida:** la contraseña queda también en el estado de Terraform, que está en el bucket privado, cifrado y versionado de la plataforma. Mejora futura: los atributos *write-only* (`password_wo`, Terraform ≥ 1.11), con los que no se guarda en el estado.
- **Dependencia nueva:** provider `hashicorp/random ~> 3.6` (en `DEPENDENCIAS.txt`).
- **Verificación:** `terraform fmt` sin cambios y `terraform validate` correcto en las cuatro plantillas y en `platform/` (aws 5.100.0 y random 3.9.1, con `init -backend=false`; no se creó nada). Pruebas: `ng test` → 58 y `./mvnw test` → 83, en verde. **Pendiente:** la prueba en AWS real, que depende de L-02 y L-03.

## D-43 · Plantilla PostgreSQL independiente, sin repositorio

- **Fecha:** 2026-11-30.
- **Contexto:** además de la opción de las plantillas con Spring Boot (D-42), los autores quieren una plantilla que cree solo la base de datos. Plantea dos problemas: no hay ninguna app de ReleEasy en su VPC que la use, y no hay código que compilar, pero todo el flujo (alta, releases, webhook, redespliegue) suponía un repositorio.
- **Decisión (elegida por los autores entre las alternativas):**
  - **Acceso por IP pública con lista blanca.** La instancia de RDS va en las subredes públicas con `publicly_accessible = true`, pero su security group solo acepta el 5432 desde `db_allowed_cidr` (una IPv4 con prefijo de /8 a /32; se rechaza `0.0.0.0/0`). El TLS es obligatorio (`rds.force_ssl`) y la contraseña tiene 32 caracteres. Se descartaron la base de datos privada con túnel de SSM (más segura, pero exige al cliente la AWS CLI y el plugin de Session Manager) y la base de datos solo privada (hoy nadie podría usarla).
  - **Sin repositorio.** Una plantilla "necesita repositorio" si tiene capa `frontend` o `backend` (`needsRepository` en el portal y en `TemplateCatalog`). La plantilla `postgresql` tiene `layers: ['database']`:
    - **Portal:** oculta el repositorio, la rama y el uso estimado, y no exige GitHub conectado. Las vistas muestran "Sin repositorio" y los releases sin commit, con "—".
    - **API:** guarda la app con `repository` y `branch` a `null` y lanza `ReleaseLauncher.launchInfrastructure`, un release con `commitSha = null`. "Redesplegar" vuelve a aplicar la infraestructura con la misma regla que la D-36: solo si el último release falló.
    - **Step Functions:** un estado `Choice` inicial (`HasSourceCode`) salta el Build si `$.repository` es nulo. En la entrada, `commitSha` vale `"none"`, porque CodeBuild no admite variables nulas.
  - **Terraform** (`templates/postgresql`): `network` con la nueva variable `enable_nat = false` (sin instancias no hace falta NAT, unos 35 USD/mes menos), el módulo `database` y un topic SNS propio para las alarmas (`db_alarms`). La salida `url` es la cadena de conexión sin contraseña (`postgresql://releasy@host:5432/app?sslmode=require`); la contraseña está en Secrets Manager de la cuenta del cliente.
  - **Coste:** solo las líneas de la base de datos, sin NAT ni instancias.
- **Riesgo asumido:** la base de datos es alcanzable desde Internet en el rango autorizado. Mitigación: lista blanca obligatoria, TLS, contraseña larga y logs en CloudWatch. Mejora futura: acceso privado con SSM o desde otras apps de la misma cuenta.
- **Verificación:** `ng test` → 62 y `./mvnw test` → 87, en verde; `terraform validate` correcto en `templates/postgresql` y en `platform/` (con el estado `Choice`). Pendiente: la prueba real. La plantilla debe estar en la rama `develop` del repo público antes de usarla, porque el deploy clona las plantillas de ahí (D-34).


## D-44 · Revisión de seguridad y plantillas con backend desplegables

- **Fecha:** 2026-11-30.
- **Contexto:** solo `angular-static` se había desplegado de verdad (D-39). Al revisar las plantillas con backend y el pipeline aparecieron fallos que impedían desplegarlas y varios problemas de seguridad. Los autores piden que las tres plantillas restantes (`springboot-api`, `angular-springboot` y `postgresql`) queden funcionales y que se revise la seguridad.
- **Fallos que impedían desplegar el backend (corregidos):**
  1. **Orden de ECR (L-02):** el build subía la imagen antes de que Terraform creara el repositorio. Ahora el build lo crea si no existe (con las credenciales del cliente) y las plantillas lo adoptan con un bloque `import` (Terraform ≥ 1.5; si ya está en el estado, no hace nada). Terraform sigue gestionándolo (también en el `destroy`) y añade una política de ciclo de vida (últimas 20 imágenes). Ya no se publica la etiqueta `latest`.
  2. **CloudFront → ALB (L-03):** el origen era `https-only` y el ALB solo escucha HTTP. Ahora es `http-only` y CloudFront añade la cabecera `X-Releasy-Origin-Verify` con un secreto aleatorio (`random_password`, sin caracteres especiales porque `*` y `?` son comodines en el ALB).
  3. **El ASG usaba `version = "$Latest"`:** Terraform no veía cambios y un commit nuevo nunca renovaba las instancias. Ahora apunta a `latest_version`, que cambia con cada imagen y dispara el *instance refresh*.
  4. **AMI:** el filtro `al2023-ami-*-x86_64` también encaja con la variante *minimal*, que no trae la AWS CLI que el user-data usa con ECR. Ahora es `al2023-ami-2023.*-x86_64`.
  5. **Nombres de ALB y target group:** `substr(prefijo, 0, 32)` podía acabar en guion (nombre inválido) o coincidir entre dos apps del mismo cliente. Ahora se usa un prefijo recortado más un hash corto del nombre completo.
  6. **Arranque de las instancias:** el *grace period* pasa de 120 a 300 s (instalar Docker, descargar la imagen y arrancar Spring Boot); Docker crea el grupo de logs si aún no existe.
  7. **Estado en modo real (D-40, puntos 2 y 3):** la máquina de estados escribe ahora todas las transiciones: `MarkRunning` al empezar, `SaveAppUrl` y `MarkSucceeded` al terminar (la URL real sustituye a la provisional de la app) y `MarkFailed` ante cualquier fallo, también antes de CodeBuild. Los releases ya no se quedan en `PENDING`. `MarkFailed` solo escribe si el release sigue en `PENDING` o `RUNNING`. CodeBuild exporta `DIST_SHA256` y `APP_URL` (`exported-variables`) y ya no escribe en DynamoDB.
  8. **Bloqueo del estado (D-40, punto 4):** `use_lockfile=true` en el backend S3.
  9. **Repos privados (L-05):** no había token. Ahora la API pide a GitHub, en cada release, un token de instalación de **solo lectura del contenido y limitado al repositorio de la app** (válido una hora; `GithubGateway.repositoryReadToken`) y lo pasa en la entrada de Step Functions. Si GitHub no lo da, el release sigue sin token: un repo público se clona igual. `DeploymentRequest.toString()` lo oculta. Alternativa descartada: guardar la clave privada de la GitHub App en Secrets Manager para que CodeBuild generase el token, porque un build comprometido podría leer entonces los repos de **todos** los clientes.
  10. **Dominio propio (D-40, punto 8):** el catálogo pide el ARN del certificado de ACM (en `us-east-1`, validado en el portal, en la API y en Terraform).
- **Seguridad (corregido):**
  1. **El código del cliente se ejecutaba con las credenciales de la plataforma** (el más grave). `npm ci`, `mvnw verify` y su Dockerfile corrían en CodeBuild con un rol que podía leer los estados de Terraform de todos los clientes, contraseñas de RDS incluidas. Ahora:
     - se compila dentro de contenedores Docker a los que no llegan las credenciales del proyecto (imágenes de la galería pública de ECR, que además evita el límite de descargas de Docker Hub);
     - build y deploy tienen **roles separados**. El de build solo puede subir a `artifacts/*` y asumir `ReleEasyDeployRole` (con External ID); solo el deploy, que no ejecuta código del cliente, accede a `tenants/*`;
     - el deploy comprueba que el SHA-256 del dist coincide con el que exportó el build;
     - se borran los enlaces simbólicos del dist y `s3 sync` usa `--no-follow-symlinks`. Así un enlace no puede publicar archivos de la máquina de deploy.
  2. **API en claro:** en `springboot-api` con `api_exposure = alb`, el ALB era público por HTTP. Ahora se le pone delante una distribución de CloudFront (`modules/backend/cdn.tf`): HTTPS con el certificado por defecto, `https-only` y sin caché. El ALB solo admite la lista de prefijos `com.amazonaws.global.cloudfront.origin-facing` y responde 403 sin la cabecera secreta. Con `api_gateway`, el security group del ALB solo se admite a sí mismo (el VPC Link), en vez de `0.0.0.0/0`.
  3. **Inyección en el user-data:** `env_vars` se insertaba como `-e K=V` sin comillas en un script que corre como root. Ahora viaja como JSON en base64 y `jq` lo escribe en un env-file (`/etc/releasy/app.env`, 600).
  4. **Instancias:** IMDSv2 obligatorio (salto 2 para el contenedor), disco raíz gp3 cifrado y `drop_invalid_header_fields` en el ALB. El Dockerfile por defecto no se ejecuta como root.
  5. **Cadena de suministro del pipeline:** el binario de Terraform se comprueba contra su SHA-256 oficial (fijado en el buildspec) y la entrada (`COMMIT_SHA`, `REPOSITORY`, `TEMPLATE_ID`…) se valida antes de usarla. El token de GitHub va en una cabecera de una sola orden, no en la URL del remoto ni en `.git/config`. Cada bloque del buildspec usa `set -eo pipefail`: antes, un fallo intermedio en un bloque multilínea no paraba el build.
  6. **Rol del cliente:** sin `route53:*` ni `acm:*` sobre `*` (las plantillas no crean ni DNS ni certificados); ACM queda en solo lectura. Las políticas ocupan 6.601 de 10.240 caracteres. **Los clientes ya conectados deben actualizar el stack.**
  7. **Plataforma:**
     - las políticas de confianza de CodeBuild y Step Functions exigen `aws:SourceAccount`;
     - el bucket de estado deniega las peticiones sin TLS;
     - `artifacts/` caduca a los 14 días y las versiones antiguas de los estados a los 90;
     - los proyectos de CodeBuild tienen tiempo máximo: 30 minutos el build y 60 el deploy.
  8. **CloudFront:** política gestionada `SecurityHeadersPolicy` (HSTS, `nosniff`, `X-Frame-Options`, `Referrer-Policy`) en el front y en la API, y regla de límite por IP en el WAF (2000 peticiones en 5 minutos), que el catálogo ya anunciaba.
- **Una sola copia de la máquina de estados:** `platform/stepfunctions.tf` carga `pipelines/state-machine.asl.json` con `templatefile`; antes eran dos copias que había que mantener a mano.
- **Riesgos asumidos:**
  - el tramo CloudFront → ALB va por HTTP dentro de la red de AWS. Para cifrarlo hace falta un dominio con certificado en el ALB;
  - un build comprometido aún podría sobrescribir el dist de otro release, pero el deploy lo rechaza por la huella;
  - el token de GitHub aparece en el historial de Step Functions y de CodeBuild. Solo lo ven los operadores de la plataforma, es de solo lectura de un repositorio y caduca en una hora;
  - las pruebas del backend no tienen Docker (Testcontainers no funciona en el build);
  - el deploy clona las plantillas de una rama y no se versionan los lockfiles de los providers.
- **Corrección:** las cifras de pruebas de la API anotadas en D-42 y D-43 (83 y 87) sumaban informes antiguos de `target/surefire-reports`. Con el directorio limpio, antes de esta decisión eran 76.
- **Verificación:**
  - `terraform fmt` sin cambios y `terraform validate` correcto en las cuatro plantillas y en `platform/`;
  - la máquina de estados se renderiza con `templatefile` y es JSON válido;
  - los buildspec son YAML válido y el bloque con el Dockerfile por defecto pasa `bash -n`;
  - `ng test` → 63 y `./mvnw test` → 79, en verde.
- **Pendiente (con confirmación de los autores):**
  - `terraform apply` de `platform/`: roles nuevos y máquina de estados;
  - actualizar el stack del rol del cliente;
  - subir las plantillas a `develop`;
  - prueba real de `springboot-api`, `angular-springboot` y `postgresql`.

## D-45 · Primera prueba real de springboot-api: alarmas del backend con un count conocido en el plan

- **Contexto (2026-12-01):**
  - se aplicó `platform/` en la cuenta `053214907144` (6 recursos creados, 6 modificados y 2 borrados) y se actualizó el stack `releasy-connection` del rol del cliente (nueva política `ReleEasy-Database`);
  - en el primer release real de `springboot-api`, el build terminó bien: clonó un repo **privado** con el token de solo lectura y publicó la imagen en el ECR que crea el propio build. La máquina de estados marcó el release `FAILED` con el motivo correcto;
  - el deploy falló en `terraform plan` con `Invalid count argument` en `modules/observability`.
- **Causa:** las alarmas de 5xx y latencia usaban `count = var.enable_alarms && var.alb_arn_suffix != "" ? 1 : 0`. El sufijo del ARN del ALB no se conoce hasta crearlo, así que en el primer despliegue Terraform no puede calcular el `count`. `terraform validate` no lo detecta: solo aparece en el `plan`. En `angular-static` no pasaba porque no tiene ALB.
- **Decisión:** nueva variable `monitor_backend` (bool, conocida en el plan) en `observability`. Las tres alarmas del backend (CPU, 5xx y latencia) dependen de `enable_alarms && monitor_backend`, y `springboot-api` y `angular-springboot` la ponen a `true`.
- **Verificación:** `terraform plan` en local (estado local, sin `apply`) de `springboot-api` (por defecto, con base de datos y con API Gateway), `angular-springboot` con base de datos y `postgresql`. Todos correctos.
- **Lección:** antes de una prueba real, ejecutar `terraform plan` además de `validate`.

## D-46 · Segunda prueba real completa: plantillas con backend y base de datos, límites de la cuenta y limpieza

- **Contexto (2026-12-01):** tras D-45, se probaron en AWS real (cuenta `053214907144`, `us-east-1`) el resto de plantillas con código, con cuatro repositorios privados de prueba de la cuenta GitHub del autor: `releasy-demo-angular`, `releasy-demo-api`, `releasy-demo-fullstack` y `releasy-demo-api-db` (Spring Boot con un endpoint `/api/db`).
- **Resultados:**
  - `springboot-api`: `SUCCEEDED` al tercer release (D-45 y el rol de servicio de Auto Scaling, más abajo). `/api/hello` respondió por CloudFront → ALB → EC2.
  - `angular-springboot`: `SUCCEEDED` al primer intento. La página obtuvo `/api/hello` por el mismo dominio, lo que valida la cabecera secreta entre CloudFront y el ALB.
  - `springboot-api` con base de datos: `SUCCEEDED` al segundo intento. `/api/db` devolvió PostgreSQL 16.13, `ssl: true` y un contador de visitas creciente.
  - `postgresql`: `FAILED` por `VpcLimitExceeded`; queda pendiente de repetir.
- **Problemas y decisiones:**
  - **Plan gratuito de AWS:** RDS rechazó la retención de copias de 7 días (`FreeTierRestrictionError`). Se mantiene el valor por defecto, adecuado para cuentas de pago, y se documenta que en el plan gratuito hay que elegir 1 día (limitación L-19 del TFM). Alternativa descartada por ahora: cambiar el valor por defecto a 1 día, que reduce la protección en cuentas de pago.
  - **Límite de 5 VPC por región:** cada app con backend crea su propia VPC (limitación L-15). Se documenta; compartir la red queda como oportunidad de crecimiento.
  - **Rol de servicio de Auto Scaling:** en el primer ASG de la cuenta, AWS creó `AWSServiceRoleForAutoScaling` y lo usó antes de que se propagara. Terraform abortó y bastó con redesplegar (L-16).
  - **502 transitorio** tras el `SUCCEEDED`, mientras arranca la instancia nueva (L-17).
  - **API local en modo real con `aws login`:** se añadió `software.amazon.awssdk:signin` al `pom.xml`. Sus credenciales caducan pronto: un `destroy` con RDS se interrumpió (`ExpiredToken`) y se recuperó con `terraform state push errored.tfstate` y `force-unlock` (procedimiento en `backend/deploy/README.md`).
- **Limpieza:** se destruyeron las seis apps de prueba (195 recursos) con `terraform destroy`, usando su estado en S3 y sus opciones guardadas. También se borraron la instantánea final de RDS y dos restos de una prueba de noviembre (un bucket vacío y un tema SNS del cliente `t-63a83f9ede`). Se conservan la plataforma y el stack `releasy-connection`, cuyo coste en reposo es casi nulo. Las apps siguen en la tabla `releasy-apps`, porque el portal no permite borrarlas; **no hay que redesplegarlas**, porque volverían a crear su infraestructura.
- **Documentación:** el capítulo 4 del TFM se actualizó (Tablas 20 y 21, L-14 a L-19, apartados 4.2.11 y 4.2.14), y también `backend/deploy/README.md` (limitaciones y recuperación de un `destroy` interrumpido).

## D-47 · Monitorización nativa con CloudWatch por aplicación

- **Contexto:** las plantillas ya producían logs y algunas alarmas, pero la PYME tenía que localizar cada recurso en la consola. Las descripciones y el estimador tampoco coincidían por completo con la telemetría desplegada, y la plataforma no administraba la retención de sus logs ni alertaba de fallos de Step Functions.
- **Decisión:** cada una de las cuatro plantillas crea siempre un dashboard CloudWatch adaptado a sus capas. CloudFront usa métricas globales y alarmas 4xx/5xx en `us-east-1`; backend muestra ASG, EC2, ALB y logs; RDS muestra capacidad, carga, latencias, IOPS, alarmas y logs. El dashboard pertenece al estado de la aplicación y se elimina con ella.
- **Coherencia:** se cuentan dos alarmas frontend, tres backend y tres RDS. La monitorización detallada describe la frecuencia de métricas EC2, no memoria. RUM y X-Ray permanecen visibles como preparatorios, sin cobrar eventos o trazas que todavía no se generan. El coste del dashboard no se incorpora hasta disponer de una constante y fuente revisadas.
- **Plataforma:** Terraform administra los dos grupos CodeBuild y el grupo Step Functions con retención y tags. Step Functions registra solo `ERROR` y nunca incluye datos de ejecución. Una alarma de ejecuciones fallidas existe siempre; su topic y suscripción SNS solo existen si se configura un email.
- **Integración:** CodeBuild exporta un único `DEPLOY_RESULT_JSON` con URL, nombre y región del dashboard. Step Functions exige esa única variable y delega el parseo en una ejecución hija de la misma máquina, de modo que JSON malformado o campos ausentes siguen `DeployFailed`/`MarkFailed`; después guarda URL, dashboard y cuenta de forma atómica. DynamoDB no requiere migración: los registros antiguos o parciales devuelven monitorización nula. La API genera un enlace regional seguro y el portal lo muestra en otra pestaña solo con una referencia completa.
- **Alcance:** Prometheus y Grafana se descartan para el MVP. RUM no instrumenta el frontend y X-Ray no instrumenta Spring Boot. ReleEasy no embebe CloudWatch ni consulta sus métricas. El rollout elegido para el TFM mantiene API y portal locales y actualiza únicamente una cuenta de prueba; una migración coordinada de todos los roles queda fuera de alcance.
- **Verificación real (2026-12-07):** `platform/` se aplicó por etapas debido a fallos intermitentes de DNS; el estado local se reconcilió importando recursos que AWS ya había creado y se actualizó el stack de `ReleEasyDeployRole`. En una aplicación real `angular-static`, el primer despliegue creó recursos parciales y falló porque un widget de métricas referenciaba varios ARN de alarmas sin una fuente reconocida. El commit `522b2a6` separó una alarma por widget y pasó **22/22 pruebas** y **5/5 validaciones** de Terraform. El redespliegue reutilizó los recursos y el estado parcial, terminó en `SUCCEEDED` y permitió abrir desde el portal el dashboard real, con widgets compactos, peticiones y errores de CloudFront y alarmas. La prueba controlada `SetAlarmState` (`ALARM` → SNS/email → `OK`) confirmó el canal de notificación, no el umbral con tráfico real. También quedaron comprobados los logs de CodeBuild con retención de 30 días, los logs `ERROR` de Step Functions sin datos de ejecución, la alarma `ExecutionsFailed`, el SNS de plataforma y las ejecuciones principal e hija de la misma máquina para parsear `DEPLOY_RESULT_JSON`. RUM y X-Ray siguen parciales; no se probaron logs de RDS.

## D-48 · Administrador de solo lectura, catálogo coherente con las plantillas y región fija en las pruebas

- **Contexto (2026-12-08):** al revisar la memoria frente al código antes de la campaña final de evidencias aparecieron tres incoherencias:
  - el administrador podía lanzar `POST /api/apps/{id}/releases` sobre la app de cualquier cliente, aunque el TFM lo describe como de solo lectura;
  - el formulario de `angular-springboot` ofrecía exponer la API por API Gateway, pero esa plantilla siempre sirve `/api/*` por CloudFront hacia el ALB y la opción no llegaba a ninguna variable;
  - la prueba de integración de la API fallaba en este Mac si no estaba definida `AWS_REGION`.
- **Decisión:**
  - `SecurityConfig` exige el rol `CLIENT` para `POST /api/apps/*/releases` (el propietario sigue comprobándose en el servicio). El portal oculta el botón «Redesplegar» al administrador. La prueba de integración comprueba el 403.
  - Se quita el grupo de exposición de la API del catálogo de `angular-springboot` y se exporta de nuevo `templates.json`. `springboot-api` lo conserva.
  - `application-test.yml` fija `releasy.aws.region: us-east-1`, de modo que las pruebas no dependen del entorno.
- **Resultado:** 86 pruebas de la API y 70 del portal en verde; `terraform test` 22/22 en plantillas y 7/7 en `platform/`.
- **TFM:** 4.3.3 se reescribió con la matriz de trazabilidad (25 requisitos), la especificación de los casos CP-01 a CP-27 (nuevos CP-26 monitorización y CP-27 cifrado), las campañas de validación y el grado de cumplimiento. Se añadieron el capítulo 5 (conclusiones y trabajo futuro) y el Anexo B, con 36 huecos de captura (Figuras 4 a 39). La guía para tomarlas está fuera del repo, en `../evidencias-tfm/LEEME.md`.
