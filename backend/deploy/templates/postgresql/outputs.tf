output "url" {
  description = "Cadena de conexion sin contrasena (la contrasena esta en Secrets Manager). El pipeline la guarda como URL del release."
  value       = local.database_url
}

output "endpoint" {
  description = "Host de la base de datos."
  value       = module.database.endpoint
}

output "secret_arn" {
  description = "Secreto de Secrets Manager con el usuario, la contrasena y la URL JDBC."
  value       = module.database.secret_arn
}

output "dashboard_name" {
  description = "Nombre del dashboard de CloudWatch de la aplicacion."
  value       = module.dashboard.dashboard_name
}

output "dashboard_region" {
  description = "Region del dashboard de CloudWatch."
  value       = module.dashboard.dashboard_region
}
