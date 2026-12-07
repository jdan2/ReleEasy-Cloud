mock_provider "aws" {}

run "frontend_con_alarmas" {
  command = plan

  variables {
    tenant_slug         = "tenant-demo"
    app_name            = "portal-web"
    template_id         = "angular-static"
    region              = "eu-west-1"
    app_url             = "https://demo.cloudfront.net"
    has_frontend        = true
    distribution_id     = "E123456789"
    frontend_alarm_arns = ["arn:aws:cloudwatch:us-east-1:123456789012:alarm:releasy-demo-4xx", "arn:aws:cloudwatch:us-east-1:123456789012:alarm:releasy-demo-5xx"]
  }

  assert {
    condition     = startswith(output.dashboard_name, "releasy-tenant-demo-portal-web-") && length(output.dashboard_name) <= 254
    error_message = "El nombre debe ser determinista, conservar el prefijo y respetar el limite."
  }

  assert {
    condition     = output.dashboard_region == "eu-west-1"
    error_message = "El modulo debe exponer la region del dashboard."
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 4
    error_message = "El dashboard frontend debe contener Markdown, dos widgets de metricas y alarmas."
  }

  assert {
    condition = alltrue([
      strcontains(output.dashboard_body, "AWS/CloudFront"),
      strcontains(output.dashboard_body, "Requests"),
      strcontains(output.dashboard_body, "4xxErrorRate"),
      strcontains(output.dashboard_body, "5xxErrorRate"),
      strcontains(output.dashboard_body, "DistributionId"),
      strcontains(output.dashboard_body, "Global"),
      strcontains(output.dashboard_body, "us-east-1")
    ])
    error_message = "Los widgets frontend deben usar las metricas, dimensiones y region globales de CloudFront."
  }
}

run "backend_sin_alarmas" {
  command = plan

  variables {
    tenant_slug            = "tenant-demo"
    app_name               = "api-demo"
    template_id            = "springboot-api"
    region                 = "eu-west-1"
    app_url                = "https://api.example.com"
    has_backend            = true
    autoscaling_group_name = "releasy-api"
    alb_arn_suffix         = "app/releasy-api/123456"
    backend_log_group_name = "/releasy/api-demo"
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 6
    error_message = "El dashboard backend sin alarmas debe contener Markdown, cuatro widgets metricos y logs."
  }

  assert {
    condition = alltrue([
      strcontains(output.dashboard_body, "AWS/EC2"),
      strcontains(output.dashboard_body, "AWS/AutoScaling"),
      strcontains(output.dashboard_body, "GroupInServiceInstances"),
      strcontains(output.dashboard_body, "AWS/ApplicationELB"),
      strcontains(output.dashboard_body, "HTTPCode_Target_4XX_Count"),
      strcontains(output.dashboard_body, "HTTPCode_Target_5XX_Count"),
      strcontains(output.dashboard_body, "TargetResponseTime"),
      strcontains(output.dashboard_body, "SOURCE '/releasy/api-demo'")
    ])
    error_message = "El bloque backend debe incluir ASG, EC2, ALB y Logs Insights."
  }

  assert {
    condition     = !strcontains(output.dashboard_body, "Estado de alarmas del backend") && !strcontains(output.dashboard_body, "AWS/RDS")
    error_message = "No debe crear widgets de alarmas vacios ni capas RDS ausentes."
  }

  assert {
    condition     = [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 9, 9, 18]
    error_message = "Un backend aislado debe comenzar debajo del encabezado sin reservar espacio frontend."
  }
}

run "base_de_datos_con_alarmas" {
  command = plan

  variables {
    tenant_slug         = "tenant-demo"
    app_name            = "datos-demo"
    template_id         = "postgresql"
    region              = "eu-west-1"
    app_url             = "postgresql://releasy@example:5432/app?sslmode=require"
    has_database        = true
    db_identifier       = "releasy-tenant-demo-datos-demo-db"
    db_log_group_name   = "/aws/rds/instance/releasy-tenant-demo-datos-demo-db/postgresql"
    database_alarm_arns = ["arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-db-cpu"]
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 8
    error_message = "El dashboard RDS debe contener Markdown, cinco widgets metricos, alarmas y logs."
  }

  assert {
    condition = alltrue([
      strcontains(output.dashboard_body, "AWS/RDS"),
      strcontains(output.dashboard_body, "CPUUtilization"),
      strcontains(output.dashboard_body, "FreeStorageSpace"),
      strcontains(output.dashboard_body, "DatabaseConnections"),
      strcontains(output.dashboard_body, "ReadLatency"),
      strcontains(output.dashboard_body, "WriteLatency"),
      strcontains(output.dashboard_body, "ReadIOPS"),
      strcontains(output.dashboard_body, "WriteIOPS"),
      strcontains(output.dashboard_body, "DBInstanceIdentifier"),
      strcontains(output.dashboard_body, "SOURCE '/aws/rds/instance/")
    ])
    error_message = "El bloque RDS debe incluir carga, capacidad, latencia, IOPS y logs."
  }

  assert {
    condition     = !strcontains(output.dashboard_body, "AWS/CloudFront") && !strcontains(output.dashboard_body, "AWS/ApplicationELB")
    error_message = "La plantilla PostgreSQL no debe incluir capas frontend o backend."
  }

  assert {
    condition     = [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 3, 9, 9, 15, 18]
    error_message = "Un bloque RDS aislado debe comenzar debajo del encabezado sin huecos."
  }
}

run "solo_markdown" {
  command = plan

  variables {
    tenant_slug = "tenant-demo"
    app_name    = "app-demo"
    template_id = "angular-static"
    region      = "eu-west-1"
    app_url     = "https://example.com"
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 1
    error_message = "Las capas ausentes deben omitir todos sus widgets."
  }
}

run "frontend_sin_identificador" {
  command = plan

  variables {
    tenant_slug  = "tenant-demo"
    app_name     = "app-demo"
    template_id  = "angular-static"
    region       = "eu-west-1"
    app_url      = "https://example.com"
    has_frontend = true
  }

  expect_failures = [aws_cloudwatch_dashboard.this]
}

run "backend_sin_cableado" {
  command = plan

  variables {
    tenant_slug = "tenant-demo"
    app_name    = "api-demo"
    template_id = "springboot-api"
    region      = "eu-west-1"
    app_url     = "https://example.com"
    has_backend = true
  }

  expect_failures = [aws_cloudwatch_dashboard.this]
}

run "database_sin_cableado" {
  command = plan

  variables {
    tenant_slug  = "tenant-demo"
    app_name     = "db-demo"
    template_id  = "postgresql"
    region       = "eu-west-1"
    app_url      = "postgresql://example"
    has_database = true
  }

  expect_failures = [aws_cloudwatch_dashboard.this]
}
