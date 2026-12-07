# -----------------------------------------------------------------------------
# angular-springboot: front (S3 + CloudFront) + backend (EC2/ASG/ALB/ECR) + obs.
#
# CloudFront sirve el front desde S3 y enruta /api/* al ALB del backend (origen
# api_origin_domain del modulo frontend), de modo que front y API comparten dominio.
# En esta plantilla se fuerza api_exposure = "alb": el punto de entrada publico es
# CloudFront, que habla con el ALB; API Gateway no se usa.
# -----------------------------------------------------------------------------

locals {
  name_prefix    = "releasy-${var.tenant_slug}-${var.app_name}"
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
  # El ALB es el origen de /api/* en CloudFront (modo alb): solo admite peticiones de
  # CloudFront con la cabecera secreta. La distribucion es la del modulo frontend.
  api_exposure            = "alb"
  create_api_distribution = false
  env_vars                = var.env_vars
  enable_xray             = var.xray_tracing

  # Credenciales de la base de datos, si la hay (SPRING_DATASOURCE_*).
  enable_database = var.database
  db_secret_arn   = var.database ? module.database[0].secret_arn : ""
  log_group_name  = local.log_group_name
}

module "frontend" {
  source = "../modules/frontend"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  app_name    = var.app_name
  tenant_slug = var.tenant_slug
  tags        = var.tags

  # CloudFront enruta /api/* al ALB del backend, con la cabecera secreta que el ALB exige.
  api_origin_domain       = module.backend.alb_dns_name
  api_origin_header_name  = module.backend.origin_header_name
  api_origin_header_value = module.backend.origin_header_value

  enable_waf          = var.waf
  enable_alarms       = var.front_alarms
  enable_rum          = var.front_rum
  custom_domain       = var.custom_domain
  domain_name         = var.domain_name
  acm_certificate_arn = var.acm_certificate_arn
  notification_email  = var.notification_email
}

module "observability" {
  source = "../modules/observability"

  name_prefix        = local.name_prefix
  log_group_name     = local.log_group_name
  log_retention_days = var.log_retention_days
  enable_alarms      = var.backend_alarms
  notification_email = var.notification_email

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
  template_id = "angular-springboot"
  region      = var.region
  app_url     = module.frontend.url

  has_frontend        = true
  distribution_id     = module.frontend.distribution_id
  frontend_alarm_arns = module.frontend.alarm_arns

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
