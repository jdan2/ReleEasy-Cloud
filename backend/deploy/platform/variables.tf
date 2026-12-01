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

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default = {
    Project   = "releasy-cloud"
    ManagedBy = "terraform"
  }
}
