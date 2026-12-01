# -----------------------------------------------------------------------------
# Modulo database: Amazon RDS for PostgreSQL (D-42).
#
# Lo usan las plantillas con Spring Boot (opcion "Base de datos") y la plantilla
# independiente postgresql. Las variables db_* coinciden con las claves del catalogo.
# -----------------------------------------------------------------------------

variable "name_prefix" {
  description = "Prefijo de nombres (releasy-<cliente>-<app>)."
  type        = string
}

variable "vpc_id" {
  description = "VPC en la que se crea la base de datos."
  type        = string
}

variable "subnet_ids" {
  description = "Subredes del grupo de subredes de RDS (al menos dos zonas de disponibilidad). Privadas, salvo en la plantilla independiente con acceso publico."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "RDS necesita subredes en al menos dos zonas de disponibilidad."
  }
}

variable "allowed_security_group_ids" {
  description = "Security groups que pueden conectarse al puerto 5432 (p. ej. el de las instancias del backend)."
  type        = list(string)
  default     = []
}

variable "allowed_cidr_blocks" {
  description = "Rangos de IP que pueden conectarse al puerto 5432. Solo en la plantilla independiente."
  type        = list(string)
  default     = []
}

variable "publicly_accessible" {
  description = "Si es true, la base de datos tiene una IP publica (solo plantilla independiente; el acceso sigue limitado a allowed_cidr_blocks)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Etiquetas comunes para todos los recursos."
  type        = map(string)
  default     = {}
}

# --- Opciones del catalogo (grupo database) ---

variable "db_instance_class" {
  description = "Clase de instancia de RDS (Graviton, familia t4g)."
  type        = string
  default     = "db.t4g.micro"

  validation {
    condition     = contains(["db.t4g.micro", "db.t4g.small", "db.t4g.medium"], var.db_instance_class)
    error_message = "db_instance_class debe ser db.t4g.micro, db.t4g.small o db.t4g.medium."
  }
}

variable "db_storage_gb" {
  description = "Almacenamiento inicial en GB (gp3). RDS lo amplia solo hasta el doble si se llena."
  type        = number
  default     = 20

  validation {
    condition     = var.db_storage_gb >= 20 && var.db_storage_gb <= 1000
    error_message = "db_storage_gb debe estar entre 20 y 1000."
  }
}

variable "db_multi_az" {
  description = "Si es true, RDS mantiene una replica en espera en otra zona y conmuta sola si falla la principal (duplica el coste)."
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "Dias que se guardan las copias de seguridad automaticas (1 a 35)."
  type        = number
  default     = 7

  validation {
    condition     = var.db_backup_retention_days >= 1 && var.db_backup_retention_days <= 35
    error_message = "db_backup_retention_days debe estar entre 1 y 35."
  }
}

variable "db_name" {
  description = "Nombre de la base de datos que se crea dentro de la instancia."
  type        = string
  default     = "app"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{0,62}$", var.db_name))
    error_message = "db_name debe empezar por una letra y contener solo minusculas, numeros y _."
  }
}

# --- Observabilidad ---

variable "log_retention_days" {
  description = "Retencion del grupo de logs de PostgreSQL en CloudWatch."
  type        = number
  default     = 14
}

variable "enable_alarms" {
  description = "Si es true, crea alarmas de CPU, espacio libre y conexiones. Se pasa aparte de alarm_topic_arn porque el ARN no se conoce hasta el apply y no puede decidir un count."
  type        = bool
  default     = false
}

variable "alarm_topic_arn" {
  description = "Topic SNS al que se envian las alarmas (obligatorio si enable_alarms es true)."
  type        = string
  default     = ""
}
