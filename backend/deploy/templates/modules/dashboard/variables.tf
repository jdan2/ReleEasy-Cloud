variable "tenant_slug" {
  description = "Identificador del cliente, usado para nombrar el dashboard."
  type        = string

  validation {
    condition     = length(var.tenant_slug) >= 1 && length(var.tenant_slug) <= 64 && can(regex("^[a-z0-9-]+$", var.tenant_slug))
    error_message = "tenant_slug debe tener 1-64 caracteres en minusculas, digitos o guiones."
  }
}

variable "app_name" {
  description = "Nombre corto de la aplicacion."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,19}$", var.app_name))
    error_message = "app_name debe tener 3-20 caracteres en minusculas, digitos o guiones, y empezar por letra."
  }
}

variable "template_id" {
  description = "Identificador de la plantilla desplegada."
  type        = string

  validation {
    condition     = contains(["angular-static", "springboot-api", "angular-springboot", "postgresql"], var.template_id)
    error_message = "template_id debe identificar una plantilla de ReleEasy."
  }
}

variable "region" {
  description = "Region de los recursos regionales de la aplicacion."
  type        = string

  validation {
    condition     = length(var.region) <= 32 && can(regex("^[a-z]{2}(?:-[a-z0-9]+)+-[0-9]+$", var.region))
    error_message = "region debe ser una region de AWS valida."
  }
}

variable "app_url" {
  description = "URL publica o cadena de conexion sin credenciales que se muestra en el encabezado."
  type        = string

  validation {
    condition     = trimspace(var.app_url) != ""
    error_message = "app_url no puede estar vacia."
  }
}

variable "has_frontend" {
  description = "Incluye los widgets de CloudFront."
  type        = bool
  default     = false
}

variable "has_backend" {
  description = "Incluye los widgets de EC2, Auto Scaling, ALB y logs del backend."
  type        = bool
  default     = false
}

variable "has_database" {
  description = "Incluye los widgets y logs de RDS PostgreSQL."
  type        = bool
  default     = false
}

variable "distribution_id" {
  description = "ID de la distribucion de CloudFront."
  type        = string
  default     = ""
}

variable "autoscaling_group_name" {
  description = "Nombre del Auto Scaling Group del backend."
  type        = string
  default     = ""
}

variable "alb_arn_suffix" {
  description = "Sufijo del ARN del Application Load Balancer."
  type        = string
  default     = ""
}

variable "backend_log_group_name" {
  description = "Grupo de logs del contenedor backend."
  type        = string
  default     = ""
}

variable "db_identifier" {
  description = "Identificador de la instancia RDS."
  type        = string
  default     = ""
}

variable "db_log_group_name" {
  description = "Grupo de logs PostgreSQL de RDS."
  type        = string
  default     = ""
}

variable "frontend_alarm_arns" {
  description = "ARN de las alarmas del frontend."
  type        = list(string)
  default     = []
}

variable "backend_alarm_arns" {
  description = "ARN de las alarmas del backend."
  type        = list(string)
  default     = []
}

variable "database_alarm_arns" {
  description = "ARN de las alarmas de la base de datos."
  type        = list(string)
  default     = []
}
