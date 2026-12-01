output "endpoint" {
  description = "Host de la base de datos (sin puerto)."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Puerto de PostgreSQL."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Nombre de la base de datos."
  value       = var.db_name
}

output "username" {
  description = "Usuario maestro de la base de datos."
  value       = local.master_user
}

output "secret_arn" {
  description = "ARN del secreto con las credenciales y la URL JDBC (lo lee el backend al arrancar)."
  # Se toma de la VERSION del secreto, que se crea despues de la instancia de RDS: asi el
  # launch template del backend (y sus instancias) esperan a que la base de datos exista.
  value = aws_secretsmanager_secret_version.db.arn
}

output "identifier" {
  description = "Identificador de la instancia de RDS (dimension de las metricas de CloudWatch)."
  value       = aws_db_instance.this.identifier
}

output "security_group_id" {
  description = "Security group de la base de datos."
  value       = aws_security_group.db.id
}
