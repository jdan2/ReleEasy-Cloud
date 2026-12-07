# -----------------------------------------------------------------------------
# springboot-api: red + backend (EC2/ASG/ALB/ECR) + observabilidad.
# -----------------------------------------------------------------------------

locals {
  name_prefix = "releasy-${var.tenant_slug}-${var.app_name}"
  # Nombre del grupo de logs, fijado aqui para que lo compartan backend y
  # observability sin crear una dependencia circular entre modulos.
  log_group_name = "/releasy/${local.name_prefix}"
}

# El pipeline de build crea el repositorio ECR (si no existe) antes del primer apply,
# para poder subir la imagen que las instancias van a arrancar. Terraform lo adopta aqui;
# si ya esta en el estado, el bloque no hace nada (D-44).
import {
  to = module.backend.aws_ecr_repository.app
  id = local.name_prefix
}

module "network" {
  source = "../modules/network"

  name_prefix = local.name_prefix
  tags        = var.tags
}

module "backend" {
  source = "../modules/backend"

  name_prefix        = local.name_prefix
  vpc_id             = module.network.vpc_id
  public_subnet_ids  = module.network.public_subnet_ids
  private_subnet_ids = module.network.private_subnet_ids
  tags               = var.tags

  container_image     = var.container_image
  instance_type       = var.instance_type
  min_instances       = var.min_instances
  max_instances       = var.max_instances
  cpu_target          = var.cpu_target
  detailed_monitoring = var.detailed_monitoring
  api_exposure        = var.api_exposure
  api_throttle_rps    = var.api_throttle_rps
  # Con api_exposure = alb, CloudFront delante del ALB da HTTPS a la API (D-44).
  create_api_distribution = true
  env_vars                = var.env_vars
  enable_xray             = var.xray_tracing

  # Credenciales de la base de datos, si la hay (SPRING_DATASOURCE_*).
  enable_database = var.database
  db_secret_arn   = var.database ? module.database[0].secret_arn : ""

  # El grupo de logs lo crea el modulo observability; aqui solo se pasa su nombre.
  log_group_name = local.log_group_name
}

module "observability" {
  source = "../modules/observability"

  name_prefix        = local.name_prefix
  log_group_name     = local.log_group_name
  log_retention_days = var.log_retention_days
  enable_alarms      = var.backend_alarms
  notification_email = var.notification_email

  # Recursos a vigilar (del modulo backend).
  monitor_backend        = true
  autoscaling_group_name = module.backend.autoscaling_group_name
  alb_arn_suffix         = module.backend.alb_arn_suffix
}

# --- Base de datos opcional (D-42): RDS PostgreSQL en las subredes privadas ---
module "database" {
  source = "../modules/database"
  count  = var.database ? 1 : 0

  name_prefix = local.name_prefix
  vpc_id      = module.network.vpc_id
  subnet_ids  = module.network.private_subnet_ids
  tags        = var.tags

  # Solo las instancias del backend pueden conectarse.
  allowed_security_group_ids = [module.backend.instance_security_group_id]

  db_instance_class        = var.db_instance_class
  db_storage_gb            = var.db_storage_gb
  db_multi_az              = var.db_multi_az
  db_backup_retention_days = var.db_backup_retention_days

  log_retention_days = var.log_retention_days
  enable_alarms      = var.backend_alarms
  alarm_topic_arn    = module.observability.alerts_topic_arn
}

module "dashboard" {
  source = "../modules/dashboard"

  tenant_slug = var.tenant_slug
  app_name    = var.app_name
  template_id = "springboot-api"
  region      = var.region
  app_url     = module.backend.api_url

  has_backend            = true
  autoscaling_group_name = module.backend.autoscaling_group_name
  alb_arn_suffix         = module.backend.alb_arn_suffix
  backend_log_group_name = module.observability.log_group_name
  backend_alarm_arns     = module.observability.alarm_arns

  has_database        = var.database
  db_identifier       = var.database ? module.database[0].identifier : ""
  db_log_group_name   = var.database ? module.database[0].log_group_name : ""
  database_alarm_arns = var.database ? module.database[0].alarm_arns : []
}
