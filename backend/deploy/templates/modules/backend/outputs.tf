output "ecr_repository_url" {
  description = "URL del repositorio ECR al que el pipeline sube la imagen del backend."
  value       = aws_ecr_repository.app.repository_url
}

output "alb_dns_name" {
  description = "DNS del ALB. Es el origen de /api/* en la plantilla combinada."
  value       = aws_lb.app.dns_name
}

output "alb_arn_suffix" {
  description = "Sufijo del ARN del ALB, para las metricas de CloudWatch (modulo observability)."
  value       = aws_lb.app.arn_suffix
}

output "autoscaling_group_name" {
  description = "Nombre del Auto Scaling Group del backend."
  value       = aws_autoscaling_group.app.name
}

output "api_url" {
  description = "URL publica (HTTPS) de la API: la de API Gateway o la de la distribucion de CloudFront. Vacia si la distribucion la crea otro modulo."
  value = (
    local.use_api_gw ? aws_apigatewayv2_stage.app[0].invoke_url :
    var.create_api_distribution ? "https://${aws_cloudfront_distribution.api[0].domain_name}" : ""
  )
}

output "api_distribution_id" {
  description = "ID de la distribucion de CloudFront de la API (vacio si no la crea este modulo)."
  value       = var.create_api_distribution && local.via_cloudfront ? aws_cloudfront_distribution.api[0].id : ""
}

output "origin_header_name" {
  description = "Cabecera que CloudFront debe enviar al ALB."
  value       = local.origin_header_name
}

output "origin_header_value" {
  description = "Valor secreto de la cabecera que el ALB exige (vacio en modo api_gateway)."
  value       = local.via_cloudfront ? random_password.origin[0].result : ""
  sensitive   = true
}

output "instance_security_group_id" {
  description = "Security group de las instancias; la base de datos solo acepta conexiones desde el."
  value       = aws_security_group.instance.id
}
