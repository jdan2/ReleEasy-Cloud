output "dashboard_name" {
  description = "Nombre determinista del dashboard de la aplicacion."
  value       = aws_cloudwatch_dashboard.this.dashboard_name
}

output "dashboard_region" {
  description = "Region de los recursos regionales mostrados por el dashboard."
  value       = var.region
}

output "dashboard_body" {
  description = "JSON efectivo del dashboard; se usa en pruebas de composicion."
  value       = local.dashboard_body
}

output "dashboard_layout" {
  description = "Posicion y tamano efectivos de cada widget para pruebas de composicion."
  value = [for widget in concat(
    local.markdown_widgets,
    local.frontend_widgets,
    local.backend_widgets,
    local.database_widgets
    ) : {
    x      = widget.x
    y      = widget.y
    width  = widget.width
    height = widget.height
  }]
}
