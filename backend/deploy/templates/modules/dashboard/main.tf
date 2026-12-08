locals {
  identity       = "${var.tenant_slug}-${var.app_name}"
  dashboard_name = "releasy-${substr(local.identity, 0, 233)}-${substr(sha256("${var.tenant_slug}/${var.app_name}"), 0, 12)}"

  frontend_height = 9
  backend_height  = 21
  frontend_y      = 3
  backend_y       = local.frontend_y + (var.has_frontend ? local.frontend_height : 0)
  database_y      = local.backend_y + (var.has_backend ? local.backend_height : 0)

  markdown_widgets = [{
    type   = "text"
    x      = 0
    y      = 0
    width  = 24
    height = 3
    properties = {
      markdown = "# ${var.app_name}\n\n**Plantilla:** ${var.template_id}  \n**Region:** ${var.region}  \n**URL:** ${var.app_url}"
    }
  }]

  frontend_widgets_all = concat([
    {
      type   = "metric"
      x      = 0
      y      = local.frontend_y
      width  = 12
      height = 6
      properties = {
        title   = "Peticiones de CloudFront"
        view    = "timeSeries"
        region  = "us-east-1"
        period  = 300
        stat    = "Sum"
        metrics = [["AWS/CloudFront", "Requests", "DistributionId", var.distribution_id, "Region", "Global"]]
      }
    },
    {
      type   = "metric"
      x      = 12
      y      = local.frontend_y
      width  = 12
      height = 6
      properties = {
        title  = "Errores de CloudFront"
        view   = "timeSeries"
        region = "us-east-1"
        period = 300
        metrics = [
          ["AWS/CloudFront", "4xxErrorRate", "DistributionId", var.distribution_id, "Region", "Global", { stat = "Average" }],
          ["AWS/CloudFront", "5xxErrorRate", "DistributionId", var.distribution_id, "Region", "Global", { stat = "Average" }]
        ]
      }
    }
    ], [for index, alarm_arn in var.frontend_alarm_arns : {
      type   = "metric"
      x      = index * 12
      y      = local.frontend_y + 6
      width  = 12
      height = 3
      properties = {
        title       = "Estado de alarma del frontend"
        view        = "timeSeries"
        region      = "us-east-1"
        annotations = { alarms = [alarm_arn] }
      }
  }])
  frontend_widgets = slice(local.frontend_widgets_all, 0, var.has_frontend ? length(local.frontend_widgets_all) : 0)

  backend_widgets_all = concat([
    {
      type   = "metric"
      x      = 0
      y      = local.backend_y
      width  = 12
      height = 6
      properties = {
        title   = "CPU del backend"
        view    = "timeSeries"
        region  = var.region
        period  = 300
        stat    = "Average"
        metrics = [["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.autoscaling_group_name]]
      }
    },
    {
      type   = "metric"
      x      = 12
      y      = local.backend_y
      width  = 12
      height = 6
      properties = {
        title   = "Instancias en servicio"
        view    = "timeSeries"
        region  = var.region
        period  = 300
        stat    = "Average"
        metrics = [["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.autoscaling_group_name]]
      }
    },
    {
      type   = "metric"
      x      = 0
      y      = local.backend_y + 6
      width  = 12
      height = 6
      properties = {
        title  = "Peticiones y respuestas del ALB"
        view   = "timeSeries"
        region = var.region
        period = 300
        metrics = [
          ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum" }],
          ["AWS/ApplicationELB", "HTTPCode_Target_4XX_Count", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum" }],
          ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum" }]
        ]
      }
    },
    {
      type   = "metric"
      x      = 12
      y      = local.backend_y + 6
      width  = 12
      height = 6
      properties = {
        title   = "Latencia p95 del ALB"
        view    = "timeSeries"
        region  = var.region
        period  = 300
        metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p95" }]]
      }
    }
    ], [for index, alarm_arn in var.backend_alarm_arns : {
      type   = "metric"
      x      = index * 8
      y      = local.backend_y + 12
      width  = 8
      height = 3
      properties = {
        title       = "Estado de alarma del backend"
        view        = "timeSeries"
        region      = var.region
        annotations = { alarms = [alarm_arn] }
      }
      }], [{
      type   = "log"
      x      = 0
      y      = local.backend_y + 15
      width  = 24
      height = 6
      properties = {
        title  = "Logs recientes del backend"
        region = var.region
        view   = "table"
        query  = "SOURCE '${var.backend_log_group_name}' | fields @timestamp, @message | sort @timestamp desc | limit 50"
      }
  }])
  backend_widgets = slice(local.backend_widgets_all, 0, var.has_backend ? length(local.backend_widgets_all) : 0)

  database_widgets_all = concat([
    {
      type   = "metric"
      x      = 0
      y      = local.database_y
      width  = 8
      height = 6
      properties = {
        title   = "CPU de RDS"
        view    = "timeSeries"
        region  = var.region
        period  = 300
        stat    = "Average"
        metrics = [["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.db_identifier]]
      }
    },
    {
      type   = "metric"
      x      = 8
      y      = local.database_y
      width  = 8
      height = 6
      properties = {
        title   = "Conexiones de RDS"
        view    = "timeSeries"
        region  = var.region
        period  = 300
        stat    = "Maximum"
        metrics = [["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", var.db_identifier]]
      }
    },
    {
      type   = "metric"
      x      = 16
      y      = local.database_y
      width  = 8
      height = 6
      properties = {
        title   = "Espacio libre de RDS"
        view    = "timeSeries"
        region  = var.region
        period  = 300
        stat    = "Minimum"
        metrics = [["AWS/RDS", "FreeStorageSpace", "DBInstanceIdentifier", var.db_identifier]]
      }
    },
    {
      type   = "metric"
      x      = 0
      y      = local.database_y + 6
      width  = 12
      height = 6
      properties = {
        title  = "Latencia de RDS"
        view   = "timeSeries"
        region = var.region
        period = 300
        metrics = [
          ["AWS/RDS", "ReadLatency", "DBInstanceIdentifier", var.db_identifier, { stat = "Average" }],
          ["AWS/RDS", "WriteLatency", "DBInstanceIdentifier", var.db_identifier, { stat = "Average" }]
        ]
      }
    },
    {
      type   = "metric"
      x      = 12
      y      = local.database_y + 6
      width  = 12
      height = 6
      properties = {
        title  = "IOPS de RDS"
        view   = "timeSeries"
        region = var.region
        period = 300
        metrics = [
          ["AWS/RDS", "ReadIOPS", "DBInstanceIdentifier", var.db_identifier, { stat = "Average" }],
          ["AWS/RDS", "WriteIOPS", "DBInstanceIdentifier", var.db_identifier, { stat = "Average" }]
        ]
      }
    }
    ], [for index, alarm_arn in var.database_alarm_arns : {
      type   = "metric"
      x      = index * 8
      y      = local.database_y + 12
      width  = 8
      height = 3
      properties = {
        title       = "Estado de alarma de la base de datos"
        view        = "timeSeries"
        region      = var.region
        annotations = { alarms = [alarm_arn] }
      }
      }], [{
      type   = "log"
      x      = 0
      y      = local.database_y + 15
      width  = 24
      height = 6
      properties = {
        title  = "Logs recientes de PostgreSQL"
        region = var.region
        view   = "table"
        query  = "SOURCE '${var.db_log_group_name}' | fields @timestamp, @message | sort @timestamp desc | limit 50"
      }
  }])
  database_widgets = slice(local.database_widgets_all, 0, var.has_database ? length(local.database_widgets_all) : 0)

  dashboard_body = jsonencode({
    widgets = concat(local.markdown_widgets, local.frontend_widgets, local.backend_widgets, local.database_widgets)
  })
}

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = local.dashboard_name
  dashboard_body = local.dashboard_body

  lifecycle {
    precondition {
      condition     = !var.has_frontend || trimspace(var.distribution_id) != ""
      error_message = "distribution_id es obligatorio cuando has_frontend es true."
    }
    precondition {
      condition = !var.has_backend || alltrue([
        trimspace(var.autoscaling_group_name) != "",
        trimspace(var.alb_arn_suffix) != "",
        trimspace(var.backend_log_group_name) != ""
      ])
      error_message = "autoscaling_group_name, alb_arn_suffix y backend_log_group_name son obligatorios cuando has_backend es true."
    }
    precondition {
      condition = !var.has_database || alltrue([
        trimspace(var.db_identifier) != "",
        trimspace(var.db_log_group_name) != ""
      ])
      error_message = "db_identifier y db_log_group_name son obligatorios cuando has_database es true."
    }
    precondition {
      condition     = var.has_frontend || length(var.frontend_alarm_arns) == 0
      error_message = "frontend_alarm_arns debe estar vacio cuando no existe frontend."
    }
    precondition {
      condition     = var.has_backend || length(var.backend_alarm_arns) == 0
      error_message = "backend_alarm_arns debe estar vacio cuando no existe backend."
    }
    precondition {
      condition     = var.has_database || length(var.database_alarm_arns) == 0
      error_message = "database_alarm_arns debe estar vacio cuando no existe base de datos."
    }
  }
}
