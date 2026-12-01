output "url" {
  description = "Cadena de conexion sin contrasena (la contrasena esta en Secrets Manager). El pipeline la guarda como URL del release."
  value       = "postgresql://${module.database.username}@${module.database.endpoint}:${module.database.port}/${module.database.db_name}?sslmode=require"
}

output "endpoint" {
  description = "Host de la base de datos."
  value       = module.database.endpoint
}

output "secret_arn" {
  description = "Secreto de Secrets Manager con el usuario, la contrasena y la URL JDBC."
  value       = module.database.secret_arn
}
