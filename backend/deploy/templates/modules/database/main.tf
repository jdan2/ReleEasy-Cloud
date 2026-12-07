# -----------------------------------------------------------------------------
# Base de datos: Amazon RDS for PostgreSQL 16 (D-42).
#
# - Cifrada en reposo, con TLS obligatorio y copias de seguridad automaticas.
# - Solo acepta conexiones de los security groups o rangos de IP indicados.
# - Credenciales en AWS Secrets Manager: el backend las lee al arrancar (user-data)
#   y las pasa al contenedor como SPRING_DATASOURCE_*. Nunca en el repositorio.
# - Logs de PostgreSQL (incluidas las consultas lentas) en CloudWatch, y alarmas
#   opcionales de CPU, espacio libre y conexiones.
# -----------------------------------------------------------------------------

locals {
  # Identificador de RDS: minusculas, numeros y guiones, maximo 63 caracteres y sin
  # guion final. Se deja margen para el sufijo -final del snapshot de cierre.
  identifier     = trim(substr("${var.name_prefix}-db", 0, 54), "-")
  engine_family  = "postgres16"
  master_user    = "releasy"
  log_group_name = "/aws/rds/instance/${local.identifier}/postgresql"
}

# --- Red: grupo de subredes y security group ---
resource "aws_db_subnet_group" "this" {
  name       = local.identifier
  subnet_ids = var.subnet_ids
  tags       = var.tags
}

resource "aws_security_group" "db" {
  name        = "${var.name_prefix}-db"
  description = "PostgreSQL: solo acepta conexiones de los origenes autorizados"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name_prefix}-db-sg" })
}

# count y no for_each: los IDs de los security groups no se conocen hasta el apply,
# pero la longitud de la lista si.
resource "aws_vpc_security_group_ingress_rule" "from_sg" {
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL desde un security group autorizado"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
}

resource "aws_vpc_security_group_ingress_rule" "from_cidr" {
  count = length(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.db.id
  description       = "PostgreSQL desde un rango de IP autorizado"
  ip_protocol       = "tcp"
  from_port         = 5432
  to_port           = 5432
  cidr_ipv4         = var.allowed_cidr_blocks[count.index]
}

# --- Parametros: TLS obligatorio y registro de consultas lentas ---
resource "aws_db_parameter_group" "this" {
  name   = local.identifier
  family = local.engine_family
  tags   = var.tags

  # Rechaza conexiones sin cifrar.
  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  # Registra en el log las consultas que tardan mas de 1 s (observabilidad).
  parameter {
    name  = "log_min_duration_statement"
    value = "1000"
  }
}

# --- Credenciales ---
# La contrasena se genera aqui y se guarda en Secrets Manager. Queda tambien en el
# estado de Terraform, que vive en el bucket privado y cifrado de la plataforma (D-42).
resource "random_password" "master" {
  length = 32
  # RDS no admite / @ " ni espacios en la contrasena del usuario maestro.
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "aws_secretsmanager_secret" "db" {
  name        = "${var.name_prefix}-db"
  description = "Credenciales de la base de datos PostgreSQL de ${var.name_prefix} (ReleEasy)."
  # Sin ventana de recuperacion: si la app se destruye y se vuelve a crear, el nombre
  # queda libre al momento. Los datos los protege el snapshot final, no este secreto.
  recovery_window_in_days = 0
  tags                    = var.tags
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  # Mismo formato que los secretos que crea RDS, mas la URL JDBC lista para Spring Boot.
  secret_string = jsonencode({
    engine   = "postgres"
    host     = aws_db_instance.this.address
    port     = aws_db_instance.this.port
    dbname   = var.db_name
    username = local.master_user
    password = random_password.master.result
    jdbcUrl  = "jdbc:postgresql://${aws_db_instance.this.address}:${aws_db_instance.this.port}/${var.db_name}?sslmode=require"
  })
}

# --- Logs de PostgreSQL en CloudWatch, con retencion (si no, RDS los crea sin caducidad) ---
resource "aws_cloudwatch_log_group" "postgresql" {
  name              = local.log_group_name
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

# --- Instancia ---
resource "aws_db_instance" "this" {
  identifier     = local.identifier
  engine         = "postgres"
  engine_version = "16"
  instance_class = var.db_instance_class

  db_name  = var.db_name
  username = local.master_user
  password = random_password.master.result
  port     = 5432

  # Almacenamiento gp3 cifrado; RDS lo amplia solo hasta el doble si se llena.
  storage_type          = "gp3"
  allocated_storage     = var.db_storage_gb
  max_allocated_storage = var.db_storage_gb * 2
  storage_encrypted     = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = var.publicly_accessible
  parameter_group_name   = aws_db_parameter_group.this.name
  multi_az               = var.db_multi_az

  backup_retention_period    = var.db_backup_retention_days
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true
  apply_immediately          = true

  # Al destruir la app se guarda un snapshot final: borrar la aplicacion no borra los datos.
  skip_final_snapshot       = false
  final_snapshot_identifier = "${local.identifier}-final"
  deletion_protection       = false

  enabled_cloudwatch_logs_exports = ["postgresql"]

  tags = var.tags

  # El grupo de logs debe existir antes para que RDS no lo cree sin retencion.
  depends_on = [aws_cloudwatch_log_group.postgresql]
}

# --- Alarmas (opcionales) ---
resource "aws_cloudwatch_metric_alarm" "cpu" {
  count               = var.enable_alarms ? 1 : 0
  alarm_name          = "${var.name_prefix}-db-cpu-alta"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  treat_missing_data  = "notBreaching"
  alarm_description   = "CPU media de la base de datos por encima del 80%."
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
  dimensions = {
    DBInstanceIdentifier = aws_db_instance.this.identifier
  }
  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "storage" {
  count               = var.enable_alarms ? 1 : 0
  alarm_name          = "${var.name_prefix}-db-espacio-bajo"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "FreeStorageSpace"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Minimum"
  # Menos del 10 % del almacenamiento inicial (la metrica va en bytes).
  threshold          = var.db_storage_gb * 1024 * 1024 * 1024 * 0.1
  treat_missing_data = "notBreaching"
  alarm_description  = "Queda menos del 10% del espacio inicial de la base de datos."
  alarm_actions      = [var.alarm_topic_arn]
  ok_actions         = [var.alarm_topic_arn]
  dimensions = {
    DBInstanceIdentifier = aws_db_instance.this.identifier
  }
  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "connections" {
  count               = var.enable_alarms ? 1 : 0
  alarm_name          = "${var.name_prefix}-db-conexiones"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "DatabaseConnections"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Maximum"
  # db.t4g.micro admite unas 80 conexiones; se avisa antes de llegar al limite.
  threshold          = 60
  treat_missing_data = "notBreaching"
  alarm_description  = "Mas de 60 conexiones abiertas a la base de datos."
  alarm_actions      = [var.alarm_topic_arn]
  ok_actions         = [var.alarm_topic_arn]
  dimensions = {
    DBInstanceIdentifier = aws_db_instance.this.identifier
  }
  tags = var.tags
}
