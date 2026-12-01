# -----------------------------------------------------------------------------
# Plantilla postgresql: base de datos PostgreSQL independiente (RDS), sin codigo que
# compilar ni repositorio (D-43). Accesible desde Internet solo desde el rango de IP
# que indica el cliente, con TLS obligatorio.
#
# Las variables de las opciones tienen el nombre de su clave en el catalogo (D-41).
# -----------------------------------------------------------------------------

variable "region" {
  description = "Region de AWS donde se despliega la base de datos."
  type        = string
  default     = "eu-west-1"
}

variable "tenant_role_arn" {
  description = "ARN del rol ReleEasyDeployRole de la cuenta del cliente. Si se informa, el provider aws lo asume (el estado S3 sigue usando las credenciales de la plataforma). Vacio = credenciales del entorno."
  type        = string
  default     = ""
}

variable "external_id" {
  description = "External ID para asumir tenant_role_arn."
  type        = string
  default     = ""
  sensitive   = true
}

variable "app_name" {
  description = "Nombre corto de la aplicacion (slug)."
  type        = string
}

variable "tenant_slug" {
  description = "Identificador del cliente propietario."
  type        = string
}

variable "tags" {
  description = "Etiquetas comunes para todos los recursos."
  type        = map(string)
  default     = {}
}

# --- Opciones del catalogo (grupos db-access, database, db-observability, notifications) ---

variable "db_allowed_cidr" {
  description = "Rango de IP (IPv4, notacion CIDR) desde el que se puede conectar a la base de datos, p. ej. la IP de la oficina con /32."
  type        = string

  validation {
    condition     = can(cidrhost(var.db_allowed_cidr, 0)) && can(regex("^[0-9.]+/[0-9]+$", var.db_allowed_cidr))
    error_message = "db_allowed_cidr debe ser un rango IPv4 en notacion CIDR, p. ej. 203.0.113.10/32."
  }

  validation {
    condition     = !can(regex("/[0-7]$", var.db_allowed_cidr))
    error_message = "db_allowed_cidr es demasiado amplio: el prefijo debe ser /8 o mayor."
  }
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_storage_gb" {
  type    = number
  default = 20
}

variable "db_multi_az" {
  type    = bool
  default = false
}

variable "db_backup_retention_days" {
  type    = number
  default = 7
}

variable "db_alarms" {
  description = "Si es true, crea alarmas de CPU, espacio libre y conexiones, con aviso por email."
  type        = bool
  default     = true
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "notification_email" {
  type    = string
  default = ""
}
