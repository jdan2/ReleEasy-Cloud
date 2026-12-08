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
    condition     = length(jsondecode(output.dashboard_body).widgets) == 5
    error_message = "El dashboard frontend debe contener Markdown, dos widgets de metricas y una anotacion por alarma."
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

  assert {
    condition     = [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 9, 9] && [for widget in jsondecode(output.dashboard_body).widgets : widget.x] == [0, 0, 12, 0, 12] && [for widget in jsondecode(output.dashboard_body).widgets : widget.width] == [24, 12, 12, 12, 12]
    error_message = "Las dos alarmas frontend deben compartir una fila sin solaparse."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Cada widget metric debe declarar region y una fuente valida."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      !can(widget.properties.metrics) && widget.properties.region == "us-east-1" && length(widget.properties.annotations.alarms) == 1 && startswith(widget.properties.annotations.alarms[0], "arn:aws:cloudwatch:us-east-1:")
      if try(length(widget.properties.annotations.alarms) > 0, false)
    ])
    error_message = "Cada alarma frontend debe usar una anotacion oficial independiente en us-east-1 y sin metricas ficticias."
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

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Cada widget metric backend debe declarar region y una fuente valida."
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
    error_message = "El dashboard RDS debe contener Markdown, cinco widgets metricos, una alarma y logs."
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

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Cada widget metric RDS debe declarar region y una fuente valida."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      !can(widget.properties.metrics) && widget.properties.region == "eu-west-1" && length(widget.properties.annotations.alarms) == 1
      if try(length(widget.properties.annotations.alarms) > 0, false)
    ])
    error_message = "Cada alarma RDS debe ser una anotacion independiente, regional y sin metricas ficticias."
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

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Una composicion vacia no debe contener widgets metric sin fuente."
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

run "frontend_sin_alarmas" {
  command = plan

  variables {
    tenant_slug     = "tenant-demo"
    app_name        = "portal-web"
    template_id     = "angular-static"
    region          = "eu-west-1"
    app_url         = "https://demo.cloudfront.net"
    has_frontend    = true
    distribution_id = "E123456789"
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 3 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3]
    error_message = "Frontend sin alarmas debe omitir por completo la fila de estado."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Frontend sin alarmas no debe contener widgets metric sin fuente."
  }
}

run "backend_con_alarmas_sin_rds" {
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
    backend_alarm_arns = [
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-cpu",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-5xx",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-latencia"
    ]
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 9 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 9, 9, 15, 15, 15, 18]
    error_message = "Backend con alarmas debe generar un widget por cada uno de sus tres ARN."
  }

  assert {
    condition     = [for widget in slice(jsondecode(output.dashboard_body).widgets, 5, 8) : widget.x] == [0, 8, 16] && [for widget in slice(jsondecode(output.dashboard_body).widgets, 5, 8) : widget.width] == [8, 8, 8]
    error_message = "Las tres alarmas backend deben repartirse sin solaparse en 24 columnas."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
      ]) && alltrue([
      for widget in slice(jsondecode(output.dashboard_body).widgets, 5, 8) :
      !can(widget.properties.metrics) && widget.properties.region == "eu-west-1" && length(widget.properties.annotations.alarms) == 1
    ])
    error_message = "Cada alarma backend debe ser una anotacion independiente, regional y sin metricas ficticias."
  }
}

run "backend_sin_alarmas_con_rds" {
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
    has_database           = true
    db_identifier          = "releasy-api-db"
    db_log_group_name      = "/aws/rds/instance/releasy-api-db/postgresql"
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 12 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 9, 9, 18, 24, 24, 24, 30, 30, 39]
    error_message = "Backend y RDS sin alarmas deben omitir ambos grupos de estado."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Backend y RDS sin alarmas no deben contener widgets metric sin fuente."
  }
}

run "backend_con_alarmas_y_rds" {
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
    backend_alarm_arns = [
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-cpu",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-5xx",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-latencia"
    ]
    has_database      = true
    db_identifier     = "releasy-api-db"
    db_log_group_name = "/aws/rds/instance/releasy-api-db/postgresql"
    database_alarm_arns = [
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-db-cpu",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-db-storage",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-db-connections"
    ]
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 18 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 9, 9, 15, 15, 15, 18, 24, 24, 24, 30, 30, 36, 36, 36, 39]
    error_message = "Spring Boot con RDS debe conservar el orden y crear seis widgets de alarma independientes."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
      ]) && alltrue([
      for widget in concat(slice(jsondecode(output.dashboard_body).widgets, 5, 8), slice(jsondecode(output.dashboard_body).widgets, 14, 17)) :
      !can(widget.properties.metrics) && widget.properties.region == "eu-west-1" && length(widget.properties.annotations.alarms) == 1
    ])
    error_message = "Las alarmas backend y RDS deben ser anotaciones independientes en la region de la aplicacion."
  }
}

run "fullstack_sin_alarmas_ni_rds" {
  command = plan

  variables {
    tenant_slug            = "tenant-demo"
    app_name               = "full-demo"
    template_id            = "angular-springboot"
    region                 = "eu-west-1"
    app_url                = "https://full.example.com"
    has_frontend           = true
    distribution_id        = "E123456789"
    has_backend            = true
    autoscaling_group_name = "releasy-full"
    alb_arn_suffix         = "app/releasy-full/123456"
    backend_log_group_name = "/releasy/full-demo"
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 8 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 12, 12, 18, 18, 27]
    error_message = "Fullstack sin alarmas ni RDS debe omitir solo los widgets opcionales."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "Fullstack sin alarmas no debe contener widgets metric sin fuente."
  }
}

run "fullstack_completo" {
  command = plan

  variables {
    tenant_slug     = "tenant-demo"
    app_name        = "full-demo"
    template_id     = "angular-springboot"
    region          = "eu-west-1"
    app_url         = "https://full.example.com"
    has_frontend    = true
    distribution_id = "E123456789"
    frontend_alarm_arns = [
      "arn:aws:cloudwatch:us-east-1:123456789012:alarm:releasy-full-4xx",
      "arn:aws:cloudwatch:us-east-1:123456789012:alarm:releasy-full-5xx"
    ]
    has_backend            = true
    autoscaling_group_name = "releasy-full"
    alb_arn_suffix         = "app/releasy-full/123456"
    backend_log_group_name = "/releasy/full-demo"
    backend_alarm_arns = [
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-cpu",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-5xx",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-latencia"
    ]
    has_database      = true
    db_identifier     = "releasy-full-db"
    db_log_group_name = "/aws/rds/instance/releasy-full-db/postgresql"
    database_alarm_arns = [
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-db-cpu",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-db-storage",
      "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-db-connections"
    ]
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 22 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 9, 9, 12, 12, 18, 18, 24, 24, 24, 27, 33, 33, 33, 39, 39, 45, 45, 45, 48]
    error_message = "Fullstack completo debe conservar los indices previstos y ocho alarmas independientes."
  }

  assert {
    condition     = [for widget in slice(jsondecode(output.dashboard_body).widgets, 3, 5) : widget.x] == [0, 12] && [for widget in slice(jsondecode(output.dashboard_body).widgets, 9, 12) : widget.x] == [0, 8, 16] && [for widget in slice(jsondecode(output.dashboard_body).widgets, 18, 21) : widget.x] == [0, 8, 16]
    error_message = "Las alarmas fullstack deben repartirse por capa sin solaparse."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
      ]) && alltrue([
      for widget in concat(slice(jsondecode(output.dashboard_body).widgets, 3, 5), slice(jsondecode(output.dashboard_body).widgets, 9, 12), slice(jsondecode(output.dashboard_body).widgets, 18, 21)) :
      !can(widget.properties.metrics) && length(widget.properties.annotations.alarms) == 1
      ]) && alltrue([
      for widget in slice(jsondecode(output.dashboard_body).widgets, 3, 5) : widget.properties.region == "us-east-1"
      ]) && alltrue([
      for widget in concat(slice(jsondecode(output.dashboard_body).widgets, 9, 12), slice(jsondecode(output.dashboard_body).widgets, 18, 21)) : widget.properties.region == "eu-west-1"
    ])
    error_message = "Cada alarma fullstack debe usar una anotacion independiente y la region de su capa."
  }
}

run "base_de_datos_sin_alarmas" {
  command = plan

  variables {
    tenant_slug       = "tenant-demo"
    app_name          = "datos-demo"
    template_id       = "postgresql"
    region            = "eu-west-1"
    app_url           = "postgresql://releasy@example:5432/app?sslmode=require"
    has_database      = true
    db_identifier     = "releasy-tenant-demo-datos-demo-db"
    db_log_group_name = "/aws/rds/instance/releasy-tenant-demo-datos-demo-db/postgresql"
  }

  assert {
    condition     = length(jsondecode(output.dashboard_body).widgets) == 7 && [for widget in jsondecode(output.dashboard_body).widgets : widget.y] == [0, 3, 3, 3, 9, 9, 18]
    error_message = "RDS sin alarmas debe omitir por completo la fila de estado."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(output.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
    ])
    error_message = "RDS sin alarmas no debe contener widgets metric sin fuente."
  }
}
