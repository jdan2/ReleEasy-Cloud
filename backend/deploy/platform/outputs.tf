output "state_bucket_name" {
  description = "Bucket del estado de Terraform. El pipeline lo usa con -backend-config."
  value       = aws_s3_bucket.state.bucket
}

output "state_machine_arn" {
  description = "ARN de la maquina de estados. Es el RELEASY_STATE_MACHINE_ARN del backend en modo real."
  value       = aws_sfn_state_machine.deploy.arn
}

output "codebuild_build_project" {
  description = "Nombre del proyecto CodeBuild de build."
  value       = aws_codebuild_project.build.name
}

output "codebuild_deploy_project" {
  description = "Nombre del proyecto CodeBuild de deploy."
  value       = aws_codebuild_project.deploy.name
}

output "codebuild_role_arns" {
  description = "ARN de los roles de CodeBuild (build y deploy); los dos asumen ReleEasyDeployRole en la cuenta del cliente."
  value = {
    build  = aws_iam_role.codebuild_build.arn
    deploy = aws_iam_role.codebuild_deploy.arn
  }
}

output "role_template_url" {
  description = "URL publica de la plantilla del rol del cliente. Es el RELEASY_AWS_ROLE_TEMPLATE_URL del backend."
  value       = "https://${aws_s3_bucket.public.bucket}.s3.${var.region}.amazonaws.com/${aws_s3_object.role_template.key}"
}

output "dynamodb_tables" {
  description = "Nombres de las tablas DynamoDB de la plataforma."
  value = {
    users    = aws_dynamodb_table.users.name
    tenants  = aws_dynamodb_table.tenants.name
    apps     = aws_dynamodb_table.apps.name
    releases = aws_dynamodb_table.releases.name
  }
}

output "platform_log_groups" {
  description = "Grupos de logs administrados de CodeBuild y Step Functions."
  value = {
    build          = aws_cloudwatch_log_group.codebuild_build.name
    deploy         = aws_cloudwatch_log_group.codebuild_deploy.name
    step_functions = aws_cloudwatch_log_group.step_functions.name
  }
}

output "deploy_failure_alarm_name" {
  description = "Nombre de la alarma de ejecuciones fallidas del pipeline."
  value       = aws_cloudwatch_metric_alarm.deploy_failed.alarm_name
}

output "platform_alerts_topic_arn" {
  description = "ARN del topic de alertas de plataforma; vacio si no se configuro email."
  value       = var.platform_alert_email != "" ? aws_sns_topic.platform_alerts[0].arn : ""
}
