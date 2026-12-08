# -----------------------------------------------------------------------------
# Observabilidad de la plataforma: logs administrados, alarma del pipeline y
# notificaciones opcionales. Estos recursos viven en la cuenta de la plataforma.
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "codebuild_build" {
  name              = "/aws/codebuild/releasy-build"
  retention_in_days = var.platform_log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "codebuild_deploy" {
  name              = "/aws/codebuild/releasy-deploy"
  retention_in_days = var.platform_log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "step_functions" {
  name              = "/aws/vendedlogs/states/releasy-deploy"
  retention_in_days = var.platform_log_retention_days
  tags              = var.tags
}

resource "aws_sns_topic" "platform_alerts" {
  count = var.platform_alert_email != "" ? 1 : 0
  name  = "releasy-platform-alerts"
  tags  = var.tags
}

resource "aws_sns_topic_subscription" "platform_email" {
  count     = var.platform_alert_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.platform_alerts[0].arn
  protocol  = "email"
  endpoint  = var.platform_alert_email
}

resource "aws_cloudwatch_metric_alarm" "deploy_failed" {
  alarm_name          = "releasy-deploy-executions-failed"
  alarm_description   = "Una o mas ejecuciones del pipeline de despliegue han fallado."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ExecutionsFailed"
  namespace           = "AWS/States"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  dimensions = {
    StateMachineArn = aws_sfn_state_machine.deploy.arn
  }

  alarm_actions = var.platform_alert_email != "" ? [aws_sns_topic.platform_alerts[0].arn] : []
  ok_actions    = var.platform_alert_email != "" ? [aws_sns_topic.platform_alerts[0].arn] : []
  tags          = var.tags
}
