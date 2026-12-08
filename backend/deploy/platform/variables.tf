# -----------------------------------------------------------------------------
# Infraestructura de la plataforma ReleEasy (cuenta propia). Se despliega una vez.
# -----------------------------------------------------------------------------

variable "region" {
  description = "Region de AWS de la plataforma."
  type        = string
  default     = "eu-west-1"
}

variable "state_bucket_name" {
  description = <<-EOT
    Nombre del bucket S3 donde el pipeline guarda el estado de Terraform de las apps de
    los clientes (clave tenants/<tenantId>/<appId>/terraform.tfstate). Debe ser unico.
  EOT
  type        = string
}

variable "artifact_retention_days" {
  description = "Dias que se conservan los dist de los releases (artifacts/) en el bucket de estado."
  type        = number
  default     = 14
}

variable "releasy_repo_url" {
  description = <<-EOT
    URL del repositorio publico de ReleEasy del que el deploy clona las plantillas Terraform
    (backend/deploy/templates/<templateId>). Sin credenciales.
  EOT
  type        = string
  default     = "https://github.com/jdan2/ReleEasy-Cloud"
}

variable "releasy_repo_branch" {
  description = "Rama del repositorio de ReleEasy que el deploy clona para obtener las plantillas."
  type        = string
  default     = "develop"
}

variable "platform_log_retention_days" {
  description = "Dias de retencion de los logs de CodeBuild y Step Functions."
  type        = number
  default     = 30

  validation {
    condition = contains([
      1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731,
      1096, 1827, 2192, 2557, 2922, 3288, 3653
    ], var.platform_log_retention_days)
    error_message = "platform_log_retention_days debe ser un valor de retencion admitido por CloudWatch Logs."
  }
}

variable "platform_alert_email" {
  description = "Email opcional para los fallos del pipeline; vacio desactiva SNS de plataforma."
  type        = string
  default     = ""

  validation {
    condition = var.platform_alert_email == "" || (
      var.platform_alert_email == trimspace(var.platform_alert_email) &&
      length(var.platform_alert_email) <= 254 &&
      can(regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$", var.platform_alert_email))
    )
    error_message = "platform_alert_email debe estar vacio o ser un email valido, sin espacios exteriores y de maximo 254 caracteres."
  }
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default = {
    Project   = "releasy-cloud"
    ManagedBy = "terraform"
  }
}
