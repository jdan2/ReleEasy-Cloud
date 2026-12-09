/**
 * Tipos del contrato entre el portal y la API de la plataforma. Las fechas son texto ISO-8601.
 *
 * Este contrato lo define el portal y de momento solo lo implementa el modo demo (`core/mock`). El
 * backend tendrá que adaptarse a él (ver backend/docs/decisiones.md, decisión D-18).
 */

// ---------- Usuarios y sesión ----------

export type Role = 'ADMIN' | 'CLIENT';

export interface User {
  id: string;
  email: string;
  name: string;
  role: Role;
  /** Cliente al que pertenece el usuario; `null` para el administrador. */
  tenantId: string | null;
}

export interface Session {
  /** Token opaco que se envía como `Authorization: Bearer <token>`. */
  token: string;
  user: User;
}

export interface LoginRequest {
  email: string;
  password: string;
}

export interface RegisterRequest {
  companyName: string;
  email: string;
  password: string;
}

// ---------- Clientes y conexiones ----------

export type ConnectionStatus = 'NOT_CONNECTED' | 'CONNECTED';

/**
 * Conexión con la cuenta AWS del propio cliente: un rol IAM que confía en la cuenta de la plataforma
 * y exige el `externalId` (ver D-18).
 */
export interface AwsConnection {
  status: ConnectionStatus;
  /** Identificador secreto que debe exigir la política de confianza del rol. */
  externalId: string;
  /** Cuenta AWS de la plataforma, en la que debe confiar el rol. */
  platformAccountId: string;
  /** Región AWS de la plataforma; la consola de CloudFormation del Quick-create se abre en ella. */
  region: string;
  /** URL pública de la plantilla del rol; vacía si aún no está publicada. */
  roleTemplateUrl: string;
  roleArn: string | null;
  accountId: string | null;
  connectedAt: string | null;
}

/** Instalación de la GitHub App de ReleEasy en la cuenta u organización del cliente. */
export interface GithubConnection {
  status: ConnectionStatus;
  accountLogin: string | null;
  installationId: number | null;
  /** Usuario de GitHub que autorizó la conexión (OAuth, D-26). */
  authorizedBy: string | null;
  connectedAt: string | null;
}

export interface Tenant {
  id: string;
  name: string;
  email: string;
  aws: AwsConnection;
  github: GithubConnection;
  appCount: number;
  createdAt: string;
}

export interface ConnectAwsRequest {
  roleArn: string;
}

/**
 * Lo que GitHub entrega al portal al volver de instalar o autorizar la GitHub App (D-26): un código
 * OAuth de un solo uso y, si se acaba de instalar, el `installation_id`.
 */
export interface ConnectGithubRequest {
  code: string;
  installationId?: number | null;
}

export interface GithubRepository {
  fullName: string;
  description: string;
  private: boolean;
  defaultBranch: string;
  branches: string[];
}

// ---------- Aplicaciones y releases ----------

export type ReleaseStatus = 'PENDING' | 'RUNNING' | 'SUCCEEDED' | 'FAILED';
export type TemplateId = 'angular-static' | 'springboot-api' | 'angular-springboot' | 'postgresql';

/** Valor de una opción de plantilla (interruptor, número, texto o pares clave-valor). */
export type OptionValue = boolean | number | string | Record<string, string>;
export type AppOptions = Record<string, OptionValue>;
/** Uso estimado por el cliente (visitas, peticiones...), usado para estimar costes. */
export type UsageEstimate = Record<string, number>;

export interface AppMonitoring {
  dashboardName: string;
  region: string;
  accountId: string;
  consoleUrl: string;
}

export interface App {
  id: string;
  tenantId: string;
  name: string;
  templateId: TemplateId;
  /** `null` en las plantillas sin código (postgresql, D-43). */
  repository: string | null;
  branch: string | null;
  options: AppOptions;
  usage: UsageEstimate;
  url: string;
  monitoring: AppMonitoring | null;
  createdAt: string;
  updatedAt: string;
}

export interface CreateAppRequest {
  name: string;
  templateId: TemplateId;
  /** `null` en las plantillas sin código (postgresql, D-43). */
  repository: string | null;
  branch: string | null;
  options: AppOptions;
  usage: UsageEstimate;
}

export interface Release {
  id: string;
  appId: string;
  /** `null` en las plantillas sin código: el release solo aplica la infraestructura (D-43). */
  commitSha: string | null;
  commitMessage: string | null;
  status: ReleaseStatus;
  url: string | null;
  errorMessage: string | null;
  createdAt: string;
  updatedAt: string;
}
