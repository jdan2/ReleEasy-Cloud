import { AppOptions, OptionValue, TemplateId, UsageEstimate } from '../api/models';
import { OptionField, OptionGroup, Template, UsageField, UsagePreset, VisibleWhen } from './template.model';

/*
 * Catálogo de plantillas. Cada grupo de opciones corresponde a componentes opcionales de AWS que
 * activa el módulo Terraform de la plantilla. Las claves de los campos son también los nombres de
 * las variables de Terraform: el pipeline pasa las opciones tal cual (D-41).
 */

// ---------- Grupos de opciones del front (S3 + CloudFront) ----------

const FRONT_OBSERVABILITY: OptionGroup = {
  id: 'front-observability',
  title: 'Observabilidad del front',
  description: 'Saber si tu web funciona y qué experimentan tus usuarios.',
  fields: [
    {
      type: 'toggle',
      key: 'front_alarms',
      label: 'Alarmas de errores 4xx/5xx',
      help: 'Alarmas de CloudWatch sobre la tasa de errores de CloudFront, con aviso por email.',
      default: true,
    },
    {
      type: 'toggle',
      key: 'front_rum',
      label: 'Monitorización de usuarios reales (RUM, experimental)',
      help: 'Crea el monitor de CloudWatch RUM, pero no recopila eventos hasta instrumentar el frontend.',
      default: false,
    },
  ],
};

const FRONT_SECURITY: OptionGroup = {
  id: 'front-security',
  title: 'Seguridad',
  description: 'Protección frente a tráfico malicioso.',
  fields: [
    {
      type: 'toggle',
      key: 'waf',
      label: 'Firewall de aplicaciones (AWS WAF)',
      help: 'Reglas gestionadas de AWS contra ataques comunes (inyecciones, bots) y límite de peticiones por IP.',
      default: false,
    },
  ],
};

const FRONT_DOMAIN: OptionGroup = {
  id: 'front-domain',
  title: 'Dominio',
  description: 'Por defecto la app usa un dominio *.cloudfront.net.',
  fields: [
    {
      type: 'toggle',
      key: 'custom_domain',
      label: 'Dominio propio',
      help: 'Necesitas un certificado TLS de ACM (gratuito) para ese dominio. Al terminar, crea en tu DNS un CNAME del dominio hacia la URL de CloudFront.',
      default: false,
    },
    {
      type: 'text',
      key: 'domain_name',
      label: 'Nombre de dominio',
      placeholder: 'www.mitienda.es',
      pattern: '^([a-z0-9-]+\\.)+[a-z]{2,}$',
      patternMessage: 'Introduce un dominio válido en minúsculas (p. ej. www.mitienda.es).',
      required: true,
      default: '',
      visibleWhen: { key: 'custom_domain', equals: true },
    },
    {
      type: 'text',
      key: 'acm_certificate_arn',
      label: 'Certificado de ACM (ARN)',
      help: 'Créalo en tu cuenta en la región us-east-1 (CloudFront solo usa certificados de esa región) y valídalo antes de desplegar.',
      placeholder: 'arn:aws:acm:us-east-1:123456789012:certificate/…',
      pattern: '^arn:aws:acm:us-east-1:\\d{12}:certificate/[0-9a-f-]{36}$',
      patternMessage: 'Introduce el ARN de un certificado de ACM de la región us-east-1.',
      required: true,
      default: '',
      visibleWhen: { key: 'custom_domain', equals: true },
    },
  ],
};

// ---------- Grupos de opciones del back (EC2 con Auto Scaling detrás de un ALB, D-23) ----------

const BACK_EXPOSURE: OptionGroup = {
  id: 'back-exposure',
  title: 'Exposición de la API',
  description: 'Cómo llegan las peticiones a tu backend.',
  fields: [
    {
      type: 'select',
      key: 'api_exposure',
      label: 'Punto de entrada',
      help: 'Con el balanceador, CloudFront le da HTTPS y es el único que puede llamarlo. API Gateway se coloca delante del balanceador (que pasa a ser interno) y añade límite de peticiones y métricas por ruta.',
      default: 'alb',
      choices: [
        { value: 'alb', label: 'Balanceador de carga (ALB) con HTTPS de CloudFront' },
        { value: 'api_gateway', label: 'API Gateway (HTTP API)' },
      ],
    },
    {
      type: 'number',
      key: 'api_throttle_rps',
      label: 'Límite de peticiones por segundo',
      unit: 'req/s',
      default: 100,
      min: 1,
      max: 10_000,
      visibleWhen: { key: 'api_exposure', equals: 'api_gateway' },
    },
  ],
};

const BACK_CAPACITY: OptionGroup = {
  id: 'back-capacity',
  title: 'Capacidad',
  description: 'Tipo y número de servidores (instancias EC2) que ejecutan tu backend.',
  fields: [
    {
      type: 'select',
      key: 'instance_type',
      label: 'Tipo de instancia',
      help: 'Cada instancia ejecuta la imagen Docker de tu backend.',
      default: 't3.small',
      choices: [
        { value: 't3.micro', label: 't3.micro · 2 vCPU · 1 GB (pruebas)' },
        { value: 't3.small', label: 't3.small · 2 vCPU · 2 GB (recomendado)' },
        { value: 't3.medium', label: 't3.medium · 2 vCPU · 4 GB' },
        { value: 't3.large', label: 't3.large · 2 vCPU · 8 GB' },
      ],
    },
    { type: 'number', key: 'min_instances', label: 'Instancias mínimas', default: 1, min: 1, max: 10 },
    {
      type: 'number',
      key: 'max_instances',
      label: 'Instancias máximas',
      help: 'Si es mayor que el mínimo, se activa el autoescalado por uso de CPU.',
      default: 2,
      min: 1,
      max: 20,
    },
    { type: 'number', key: 'cpu_target', label: 'CPU objetivo del autoescalado', unit: '%', default: 70, min: 20, max: 90 },
  ],
};

const BACK_OBSERVABILITY: OptionGroup = {
  id: 'back-observability',
  title: 'Observabilidad del backend',
  description: 'Logs, métricas, trazas y alarmas.',
  fields: [
    {
      type: 'select',
      key: 'log_retention_days',
      label: 'Retención de logs',
      default: '14',
      choices: [
        { value: '7', label: '7 días' },
        { value: '14', label: '14 días' },
        { value: '30', label: '30 días' },
        { value: '90', label: '90 días' },
      ],
    },
    {
      type: 'toggle',
      key: 'backend_alarms',
      label: 'Alarmas de CPU, errores 5xx y latencia',
      help: 'Te avisan por email ante CPU alta, respuestas 5xx o latencia p95 elevada.',
      default: true,
    },
    {
      type: 'toggle',
      key: 'detailed_monitoring',
      label: 'Métricas de EC2 cada minuto (monitorización detallada)',
      help: 'Cambia la frecuencia de las métricas de EC2 de 5 minutos a 1 minuto; no instala un agente adicional.',
      default: false,
    },
    {
      type: 'toggle',
      key: 'xray_tracing',
      label: 'Trazas distribuidas (AWS X-Ray, preparatorio)',
      help: 'Prepara el daemon y los permisos de X-Ray, pero no crea trazas hasta instrumentar la aplicación Spring Boot.',
      default: false,
    },
  ],
};

const BACK_ENV: OptionGroup = {
  id: 'back-env',
  title: 'Variables de entorno',
  description: 'Configuración no sensible de tu backend. Los secretos irán a Secrets Manager (próximamente).',
  fields: [{ type: 'keyvalue', key: 'env_vars', label: 'Variables', default: {} }],
};

// ---------- Base de datos opcional del backend (RDS PostgreSQL, D-42) ----------

const DB_SHOWN: VisibleWhen = { key: 'database', equals: true };

/** Tamaño, disponibilidad y copias de la base de datos. En las plantillas con backend dependen del interruptor. */
function databaseSizingFields(shown?: VisibleWhen): OptionField[] {
  const when = shown ? { visibleWhen: shown } : {};
  return [
    {
      type: 'select',
      key: 'db_instance_class',
      label: 'Tamaño de la base de datos',
      default: 'db.t4g.micro',
      choices: [
        { value: 'db.t4g.micro', label: 'db.t4g.micro · 2 vCPU · 1 GB (pruebas y apps pequeñas)' },
        { value: 'db.t4g.small', label: 'db.t4g.small · 2 vCPU · 2 GB (recomendado)' },
        { value: 'db.t4g.medium', label: 'db.t4g.medium · 2 vCPU · 4 GB' },
      ],
      ...when,
    },
    {
      type: 'number',
      key: 'db_storage_gb',
      label: 'Almacenamiento',
      help: 'Si se llena, AWS lo amplía solo hasta el doble.',
      unit: 'GB',
      default: 20,
      min: 20,
      max: 1000,
      ...when,
    },
    {
      type: 'toggle',
      key: 'db_multi_az',
      label: 'Alta disponibilidad (Multi-AZ)',
      help: 'Una réplica en espera en otra zona toma el relevo si falla la principal. Duplica el coste.',
      default: false,
      ...when,
    },
    {
      type: 'select',
      key: 'db_backup_retention_days',
      label: 'Copias de seguridad',
      help: 'Permiten recuperar la base de datos en cualquier momento de ese periodo.',
      default: '7',
      choices: [
        { value: '1', label: '1 día' },
        { value: '7', label: '7 días' },
        { value: '14', label: '14 días' },
        { value: '35', label: '35 días' },
      ],
      ...when,
    },
  ];
}

const DATABASE: OptionGroup = {
  id: 'database',
  title: 'Base de datos',
  description: 'PostgreSQL gestionado por AWS, al que solo puede conectarse tu backend.',
  fields: [
    {
      type: 'toggle',
      key: 'database',
      label: 'Base de datos PostgreSQL (Amazon RDS)',
      help:
        'Cifrada, con copias de seguridad automáticas. Tu backend recibe la conexión en SPRING_DATASOURCE_URL, ' +
        '_USERNAME y _PASSWORD; la contraseña se guarda en AWS Secrets Manager. Usa Flyway o Liquibase para crear las tablas.',
      default: false,
    },
    ...databaseSizingFields(DB_SHOWN),
  ],
};

// ---------- Plantilla PostgreSQL independiente (D-43) ----------

const DB_ACCESS: OptionGroup = {
  id: 'db-access',
  title: 'Acceso',
  description: 'La base de datos solo acepta conexiones cifradas (TLS) desde el rango de IP que indiques.',
  fields: [
    {
      type: 'text',
      key: 'db_allowed_cidr',
      label: 'IP o rango autorizado',
      help: 'La IP pública de tu oficina o servidor terminada en /32 (por ejemplo, 203.0.113.10/32).',
      placeholder: '203.0.113.10/32',
      pattern: '^((25[0-5]|2[0-4]\\d|1?\\d?\\d)\\.){3}(25[0-5]|2[0-4]\\d|1?\\d?\\d)/([89]|[12]\\d|3[0-2])$',
      patternMessage: 'Introduce una IPv4 con su prefijo, de /8 a /32 (p. ej. 203.0.113.10/32).',
      required: true,
      default: '',
    },
  ],
};

const DB_SIZING: OptionGroup = {
  id: 'db-sizing',
  title: 'Base de datos',
  description: 'PostgreSQL 16 gestionado por AWS: parches, copias y cifrado incluidos.',
  fields: databaseSizingFields(),
};

const DB_OBSERVABILITY: OptionGroup = {
  id: 'db-observability',
  title: 'Observabilidad de la base de datos',
  description: 'Logs de PostgreSQL (errores y consultas de más de 1 s) y alarmas.',
  fields: [
    {
      type: 'select',
      key: 'log_retention_days',
      label: 'Retención de logs',
      default: '14',
      choices: [
        { value: '7', label: '7 días' },
        { value: '14', label: '14 días' },
        { value: '30', label: '30 días' },
        { value: '90', label: '90 días' },
      ],
    },
    {
      type: 'toggle',
      key: 'db_alarms',
      label: 'Alarmas de CPU, espacio libre y conexiones',
      help: 'Te avisan por email antes de que la base de datos se quede sin recursos.',
      default: true,
    },
  ],
};

const NOTIFICATIONS: OptionGroup = {
  id: 'notifications',
  title: 'Avisos',
  description: 'A dónde enviamos las alarmas.',
  fields: [
    {
      type: 'text',
      key: 'notification_email',
      label: 'Email para alarmas',
      help: 'Obligatorio si activas alguna alarma. Recibirás un email de AWS para confirmar la suscripción.',
      placeholder: 'ops@miempresa.es',
      pattern: '^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$',
      patternMessage: 'Introduce un email válido.',
      default: '',
    },
  ],
};

// ---------- Uso estimado ----------

const FRONT_USAGE: UsageField[] = [
  {
    key: 'pageViewsPerMonth',
    label: 'Visitas al mes',
    help: 'Páginas vistas en un mes.',
    unit: 'visitas',
    default: 100_000,
    min: 0,
    step: 1000,
  },
  { key: 'pageWeightMb', label: 'Peso medio de una página', unit: 'MB', default: 1.5, min: 0.1, step: 0.1 },
];

const BACK_USAGE: UsageField[] = [
  { key: 'apiRequestsPerMonth', label: 'Peticiones a la API al mes', unit: 'peticiones', default: 1_000_000, min: 0, step: 10_000 },
  { key: 'responseSizeKb', label: 'Tamaño medio de respuesta', unit: 'KB', default: 10, min: 1, step: 1 },
];

function presets(front: boolean, back: boolean): UsagePreset[] {
  const values = (pageViews: number, requests: number): UsageEstimate => ({
    ...(front ? { pageViewsPerMonth: pageViews } : {}),
    ...(back ? { apiRequestsPerMonth: requests } : {}),
  });
  return [
    { id: 'low', label: 'Bajo', description: 'Web corporativa o app interna', values: values(10_000, 100_000) },
    { id: 'medium', label: 'Medio', description: 'Tienda o servicio con clientes activos', values: values(100_000, 1_000_000) },
    { id: 'high', label: 'Alto', description: 'Producto con mucho tráfico', values: values(1_000_000, 10_000_000) },
  ];
}

// ---------- Plantillas ----------

export const TEMPLATES: readonly Template[] = [
  {
    id: 'angular-static',
    name: 'Angular',
    tagline: 'Web o SPA Angular en una CDN global',
    description:
      'Compila tu proyecto Angular y lo publica en un bucket S3 privado servido por CloudFront, con HTTPS y caché en todo el mundo.',
    layers: ['frontend'],
    awsServices: ['S3', 'CloudFront'],
    repoContract: [
      '/frontend con un proyecto Angular (package.json, package-lock.json y angular.json).',
      'Se ejecuta npm ci y npm run build con Node 22; se publica la carpeta dist/<proyecto>/browser.',
    ],
    optionGroups: [FRONT_OBSERVABILITY, FRONT_SECURITY, FRONT_DOMAIN, NOTIFICATIONS],
    usageFields: FRONT_USAGE,
    usagePresets: presets(true, false),
  },
  {
    id: 'springboot-api',
    name: 'Spring Boot',
    tagline: 'API Java en servidores con autoescalado',
    description:
      'Construye tu backend Spring Boot como imagen Docker y lo ejecuta en instancias EC2 con Auto Scaling detrás de un balanceador, con HTTPS de CloudFront o de API Gateway. Las instancias se renuevan de forma escalonada y, si las nuevas no pasan el health check, se vuelve a la versión anterior. Puede incluir una base de datos PostgreSQL.',
    layers: ['backend'],
    awsServices: ['CloudFront', 'ECR', 'EC2 Auto Scaling', 'ALB', 'VPC', 'CloudWatch Logs'],
    repoContract: [
      '/backend con Maven y Java 21; se ejecuta ./mvnw -B verify (o mvn si no hay wrapper). Las pruebas no tienen Docker disponible.',
      'Dockerfile opcional; si no hay, se usa uno basado en eclipse-temurin:21-jre que no se ejecuta como root.',
      'La app escucha en el puerto 8080 y expone /actuator/health.',
    ],
    optionGroups: [BACK_EXPOSURE, BACK_CAPACITY, DATABASE, BACK_OBSERVABILITY, BACK_ENV, NOTIFICATIONS],
    usageFields: BACK_USAGE,
    usagePresets: presets(false, true),
  },
  {
    id: 'angular-springboot',
    name: 'Angular + Spring Boot',
    tagline: 'Aplicación completa en un mismo dominio',
    description:
      'El front Angular en S3 + CloudFront y la API Spring Boot en EC2 con Auto Scaling. CloudFront envía /api/* al backend, así no hay problemas de CORS.',
    layers: ['frontend', 'backend'],
    awsServices: ['S3', 'CloudFront', 'ECR', 'EC2 Auto Scaling', 'ALB', 'VPC', 'CloudWatch Logs'],
    repoContract: [
      '/frontend con el proyecto Angular y /backend con el proyecto Spring Boot (Maven Wrapper, Java 21).',
      'El front llama a la API con rutas relativas que empiezan por /api.',
      'El backend escucha en el puerto 8080 y expone /actuator/health.',
    ],
    optionGroups: [
      FRONT_OBSERVABILITY,
      FRONT_SECURITY,
      FRONT_DOMAIN,
      // Sin BACK_EXPOSURE (D-48): aquí CloudFront es el único punto de entrada y Terraform fija el ALB.
      BACK_CAPACITY,
      DATABASE,
      BACK_OBSERVABILITY,
      BACK_ENV,
      NOTIFICATIONS,
    ],
    usageFields: [...FRONT_USAGE, ...BACK_USAGE],
    usagePresets: presets(true, true),
  },
  {
    id: 'postgresql',
    name: 'PostgreSQL',
    tagline: 'Base de datos gestionada, sin servidores que mantener',
    description:
      'Una base de datos PostgreSQL 16 en Amazon RDS, cifrada y con copias de seguridad automáticas. Se accede desde la IP que indiques y siempre con TLS. No necesita repositorio: el usuario es releasy y la contraseña queda en AWS Secrets Manager de tu cuenta.',
    layers: ['database'],
    awsServices: ['RDS PostgreSQL', 'Secrets Manager', 'VPC', 'CloudWatch Logs'],
    repoContract: [],
    optionGroups: [DB_ACCESS, DB_SIZING, DB_OBSERVABILITY, NOTIFICATIONS],
    usageFields: [],
    usagePresets: [],
  },
];

export function findTemplate(id: string): Template | undefined {
  return TEMPLATES.find((t) => t.id === id);
}

// ---------- Utilidades sobre opciones ----------

/** Si la plantilla compila código: entonces la app necesita repositorio y rama (D-43). */
export function needsRepository(template: Pick<Template, 'layers'>): boolean {
  return template.layers.includes('frontend') || template.layers.includes('backend');
}

export function allFields(template: Template): OptionField[] {
  return template.optionGroups.flatMap((g) => g.fields);
}

export function defaultOptions(template: Template): AppOptions {
  return Object.fromEntries(allFields(template).map((f) => [f.key, structuredClone(f.default) as OptionValue]));
}

export function defaultUsage(template: Template): UsageEstimate {
  return Object.fromEntries(template.usageFields.map((f) => [f.key, f.default]));
}

export function isVisible(condition: VisibleWhen | undefined, options: AppOptions): boolean {
  return !condition || options[condition.key] === condition.equals;
}

const ENV_VAR_NAME = /^[A-Z_][A-Z0-9_]*$/;
const ALARM_KEYS = ['front_alarms', 'backend_alarms', 'db_alarms'];

/** Errores de validación de las opciones (vacío si son válidas). La API aplica las mismas reglas. */
export function validateOptions(template: Template, options: AppOptions): string[] {
  const errors: string[] = [];
  for (const field of allFields(template)) {
    if (!isVisible(field.visibleWhen, options)) {
      continue;
    }
    const value = options[field.key];
    switch (field.type) {
      case 'number':
        if (typeof value !== 'number' || Number.isNaN(value) || value < field.min || value > field.max) {
          errors.push(`${field.label}: debe estar entre ${field.min} y ${field.max}.`);
        }
        break;
      case 'text': {
        const text = typeof value === 'string' ? value.trim() : '';
        if (field.required && text === '') {
          errors.push(`${field.label}: es obligatorio.`);
        } else if (text !== '' && field.pattern && !new RegExp(field.pattern).test(text)) {
          errors.push(`${field.label}: ${field.patternMessage ?? 'formato no válido.'}`);
        }
        break;
      }
      case 'select':
        // Los valores llegan a Terraform (D-41): solo se aceptan los del catálogo.
        if (!field.choices.some((c) => c.value === value)) {
          errors.push(`${field.label}: elige una de las opciones disponibles.`);
        }
        break;
      case 'keyvalue':
        for (const key of Object.keys((value as Record<string, string>) ?? {})) {
          if (!ENV_VAR_NAME.test(key)) {
            errors.push(`Variable "${key}": usa mayúsculas, dígitos y guiones bajos (p. ej. API_TIMEOUT).`);
          } else if (key.startsWith('RELEASY_')) {
            errors.push(`Variable "${key}": el prefijo RELEASY_ está reservado para la plataforma.`);
          }
        }
        break;
      default:
        break;
    }
  }
  if (typeof options['min_instances'] === 'number' && typeof options['max_instances'] === 'number') {
    if (options['min_instances'] > options['max_instances']) {
      errors.push('Instancias máximas: no puede ser menor que el mínimo.');
    }
  }
  const alarmsEnabled = ALARM_KEYS.some((key) => options[key] === true);
  const email = typeof options['notification_email'] === 'string' ? options['notification_email'].trim() : '';
  if (alarmsEnabled && email === '') {
    errors.push('Email para alarmas: es obligatorio si activas alguna alarma.');
  }
  return errors;
}

/** Resumen legible de los componentes opcionales activados, para el detalle de la app. */
export function describeOptions(template: Template, options: AppOptions): string[] {
  const lines: string[] = [];
  for (const field of allFields(template)) {
    if (!isVisible(field.visibleWhen, options)) {
      continue;
    }
    const value = options[field.key];
    if (field.type === 'toggle' && value === true) {
      lines.push(field.label);
    } else if (field.type === 'select') {
      const choice = field.choices.find((c) => c.value === value);
      lines.push(`${field.label}: ${choice?.label ?? String(value)}`);
    } else if (field.type === 'number') {
      lines.push(`${field.label}: ${String(value)}${field.unit ? ' ' + field.unit : ''}`);
    } else if (field.type === 'text' && typeof value === 'string' && value.trim() !== '') {
      lines.push(`${field.label}: ${value}`);
    } else if (field.type === 'keyvalue') {
      const count = Object.keys((value as Record<string, string>) ?? {}).length;
      if (count > 0) {
        lines.push(`${count} variable(s) de entorno`);
      }
    }
  }
  return lines;
}

export function templateName(id: TemplateId): string {
  return findTemplate(id)?.name ?? id;
}
