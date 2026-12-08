# -----------------------------------------------------------------------------
# postgresql: red (sin NAT) + base de datos RDS en las subredes publicas (D-43).
#
# Aunque la base de datos tiene IP publica, su security group solo acepta el puerto
# 5432 desde db_allowed_cidr, y el grupo de parametros rechaza conexiones sin TLS.
# -----------------------------------------------------------------------------

locals {
  name_prefix  = "releasy-${var.tenant_slug}-${var.app_name}"
  database_url = "postgresql://${module.database.username}@${module.database.endpoint}:${module.database.port}/${module.database.db_name}?sslmode=require"
}

module "network" {
  source = "../modules/network"

  name_prefix = local.name_prefix
  tags        = var.tags
  # No hay instancias que necesiten salir a internet: sin NAT (~35 USD/mes menos).
  enable_nat = false
}

module "database" {
  source = "../modules/database"

  name_prefix = local.name_prefix
  vpc_id      = module.network.vpc_id
  subnet_ids  = module.network.public_subnet_ids
  tags        = var.tags

  publicly_accessible = true
  allowed_cidr_blocks = [var.db_allowed_cidr]

  db_instance_class        = var.db_instance_class
  db_storage_gb            = var.db_storage_gb
  db_multi_az              = var.db_multi_az
  db_backup_retention_days = var.db_backup_retention_days

  log_retention_days = var.log_retention_days
  enable_alarms      = var.db_alarms
  alarm_topic_arn    = var.db_alarms ? aws_sns_topic.alerts[0].arn : ""
}

# --- Avisos por email de las alarmas ---
resource "aws_sns_topic" "alerts" {
  count = var.db_alarms ? 1 : 0
  name  = "${local.name_prefix}-alerts"
  tags  = var.tags
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.db_alarms && var.notification_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.alerts[0].arn
  protocol  = "email"
  endpoint  = var.notification_email
}

module "dashboard" {
  source = "../modules/dashboard"

  tenant_slug = var.tenant_slug
  app_name    = var.app_name
  template_id = "postgresql"
  region      = var.region
  app_url     = local.database_url

  has_database        = true
  db_identifier       = module.database.identifier
  db_log_group_name   = module.database.log_group_name
  database_alarm_arns = module.database.alarm_arns
}
