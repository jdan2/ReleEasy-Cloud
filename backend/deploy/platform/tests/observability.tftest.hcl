mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

run "observabilidad_sin_email" {
  command = plan

  variables {
    state_bucket_name           = "releasy-state-123456789012"
    region                      = "eu-west-1"
    platform_log_retention_days = 30
    platform_alert_email        = ""
  }

  assert {
    condition = (
      aws_cloudwatch_log_group.codebuild_build.name == "/aws/codebuild/releasy-build" &&
      aws_cloudwatch_log_group.codebuild_deploy.name == "/aws/codebuild/releasy-deploy" &&
      aws_cloudwatch_log_group.step_functions.name == "/aws/vendedlogs/states/releasy-deploy"
    )
    error_message = "La plataforma debe administrar sus tres grupos de logs deterministas."
  }

  assert {
    condition = (
      aws_cloudwatch_log_group.codebuild_build.retention_in_days == 30 &&
      aws_cloudwatch_log_group.codebuild_deploy.retention_in_days == 30 &&
      aws_cloudwatch_log_group.step_functions.retention_in_days == 30
    )
    error_message = "Los tres grupos deben compartir la retencion configurada."
  }

  assert {
    condition     = aws_codebuild_project.build.logs_config[0].cloudwatch_logs[0].group_name == aws_cloudwatch_log_group.codebuild_build.name && aws_codebuild_project.deploy.logs_config[0].cloudwatch_logs[0].group_name == aws_cloudwatch_log_group.codebuild_deploy.name
    error_message = "CodeBuild debe referenciar los grupos administrados por Terraform."
  }

  assert {
    condition     = aws_sfn_state_machine.deploy.logging_configuration[0].level == "ERROR" && aws_sfn_state_machine.deploy.logging_configuration[0].include_execution_data == false
    error_message = "Step Functions debe registrar solo errores y omitir los datos de ejecucion."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.deploy_failed.alarm_name == "releasy-deploy-executions-failed" && aws_cloudwatch_metric_alarm.deploy_failed.treat_missing_data == "notBreaching"
    error_message = "La alarma de ejecuciones fallidas debe existir siempre."
  }

  assert {
    condition     = length(aws_sns_topic.platform_alerts) == 0 && length(aws_sns_topic_subscription.platform_email) == 0 && output.platform_alerts_topic_arn == ""
    error_message = "Sin email no debe existir SNS de plataforma."
  }

  assert {
    condition     = !strcontains(aws_sfn_state_machine.deploy.definition, "tracing_configuration")
    error_message = "D-47 no habilita X-Ray en Step Functions."
  }

  assert {
    condition = (
      jsondecode(aws_sfn_state_machine.deploy.definition).StartAt == "RouteExecution" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.RouteExecution.Choices[0].Next == "ParseDeployResult" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.Deploy.Next == "ValidateDeployResult" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ValidateDeployResult.Choices[0].And[1].StringEquals == "DEPLOY_RESULT_JSON" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ValidateDeployResult.Choices[0].And[5].IsPresent == false &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ValidateDeployResult.Choices[0].Next == "ParseDeployResultSafely" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ValidateDeployResult.Default == "DeployFailed" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ParseDeployResultSafely.Resource == "arn:aws:states:::states:startExecution.sync:2" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ParseDeployResultSafely.Catch[0].Next == "DeployFailed" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ParseDeployResult.Parameters["result.$"] == "States.StringToJson($.deployResultJson)" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.ValidateParsedDeployResult.Default == "InvalidDeployResult" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.SaveDeploymentResult.Parameters.ExpressionAttributeValues[":u"]["S.$"] == "$.deploy.result.url" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.SaveDeploymentResult.Parameters.ExpressionAttributeValues[":dn"]["S.$"] == "$.deploy.result.dashboardName" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.SaveDeploymentResult.Parameters.ExpressionAttributeValues[":dr"]["S.$"] == "$.deploy.result.dashboardRegion" &&
      jsondecode(aws_sfn_state_machine.deploy.definition).States.SaveDeploymentResult.Next == "MarkSucceeded"
    )
    error_message = "La maquina debe validar el unico JSON, aislar el parseo y guardar el resultado atomicamente antes del exito."
  }

  assert {
    condition = (
      strcontains(aws_sfn_state_machine.deploy.definition, "DEPLOY_RESULT_JSON") &&
      strcontains(aws_sfn_state_machine.deploy.definition, "States.StringToJson") &&
      strcontains(aws_sfn_state_machine.deploy.definition, "states:startExecution.sync:2")
    )
    error_message = "El contrato debe usar un unico DEPLOY_RESULT_JSON con parseo capturable en una ejecucion hija."
  }
}

run "observabilidad_con_email" {
  command = plan

  variables {
    state_bucket_name    = "releasy-state-123456789012"
    region               = "eu-west-1"
    platform_alert_email = "ops@example.com"
  }

  assert {
    condition     = length(aws_sns_topic.platform_alerts) == 1 && length(aws_sns_topic_subscription.platform_email) == 1
    error_message = "Un email valido debe crear un unico topic y una suscripcion."
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.deploy_failed.alarm_actions) == 1 && length(aws_cloudwatch_metric_alarm.deploy_failed.ok_actions) == 1
    error_message = "La alarma debe notificar tanto ALARM como OK."
  }
}

run "retencion_invalida" {
  command = plan

  variables {
    state_bucket_name           = "releasy-state-123456789012"
    platform_log_retention_days = 2
  }

  expect_failures = [var.platform_log_retention_days]
}

run "email_invalido" {
  command = plan

  variables {
    state_bucket_name    = "releasy-state-123456789012"
    platform_alert_email = " email-invalido "
  }

  expect_failures = [var.platform_alert_email]
}

run "email_sin_arroba" {
  command = plan

  variables {
    state_bucket_name    = "releasy-state-123456789012"
    platform_alert_email = "ops.example.com"
  }

  expect_failures = [var.platform_alert_email]
}

run "email_sin_dominio_valido" {
  command = plan

  variables {
    state_bucket_name    = "releasy-state-123456789012"
    platform_alert_email = "ops@example"
  }

  expect_failures = [var.platform_alert_email]
}

run "email_demasiado_largo" {
  command = plan

  variables {
    state_bucket_name    = "releasy-state-123456789012"
    platform_alert_email = "${join("", [for _ in range(250) : "a"])}@example.com"
  }

  expect_failures = [var.platform_alert_email]
}
