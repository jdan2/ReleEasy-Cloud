mock_provider "aws" {}
mock_provider "random" {}

override_resource {
  target = module.backend.aws_ecr_repository.app
  values = {
    name           = "releasy-tenant-demo-api-demo"
    arn            = "arn:aws:ecr:eu-west-1:123456789012:repository/releasy-tenant-demo-api-demo"
    repository_url = "123456789012.dkr.ecr.eu-west-1.amazonaws.com/releasy-tenant-demo-api-demo"
  }
}

override_data {
  target = module.network.data.aws_availability_zones.available
  values = { names = ["eu-west-1a", "eu-west-1b"] }
}

override_data {
  target = module.backend.data.aws_iam_policy_document.assume_ec2
  values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
}

override_data {
  target = module.backend.data.aws_region.current
  values = { name = "eu-west-1" }
}

override_data {
  target = module.backend.data.aws_ami.al2023
  values = { id = "ami-0123456789abcdef0", root_device_name = "/dev/xvda" }
}

override_data {
  target = module.backend.data.aws_ec2_managed_prefix_list.cloudfront[0]
  values = { id = "pl-0123456789abcdef0" }
}

override_resource {
  target          = module.backend.aws_lb.app
  override_during = plan
  values = {
    arn        = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/releasy-api/123456"
    arn_suffix = "app/releasy-api/123456"
    dns_name   = "releasy-api.eu-west-1.elb.amazonaws.com"
  }
}

override_resource {
  target          = module.backend.aws_autoscaling_group.app
  override_during = plan
  values          = { name = "releasy-tenant-demo-api-demo" }
}

override_resource {
  target          = module.backend.aws_cloudfront_distribution.api[0]
  override_during = plan
  values = {
    id          = "EAPI123456"
    domain_name = "api-demo.cloudfront.net"
  }
}

override_resource {
  target          = module.observability.aws_cloudwatch_log_group.app
  override_during = plan
  values          = { name = "/releasy/releasy-tenant-demo-api-demo" }
}

run "dashboard_backend_sin_rds" {
  command = plan

  override_resource {
    target          = module.observability.aws_cloudwatch_metric_alarm.cpu[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-cpu" }
  }

  override_resource {
    target          = module.observability.aws_cloudwatch_metric_alarm.errors_5xx[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-5xx" }
  }

  override_resource {
    target          = module.observability.aws_cloudwatch_metric_alarm.latency[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-api-latency" }
  }

  variables {
    tenant_slug    = "tenant-demo"
    app_name       = "api-demo"
    region         = "eu-west-1"
    backend_alarms = true
    database       = false
  }

  assert {
    condition     = startswith(output.dashboard_name, "releasy-") && output.dashboard_region == "eu-west-1"
    error_message = "La raiz debe exponer el nombre y la region del dashboard."
  }

  assert {
    condition     = length(module.observability.alarm_arns) == 3
    error_message = "El backend debe producir exactamente tres alarmas."
  }

  assert {
    condition     = length(module.database) == 0
    error_message = "Spring Boot sin RDS no debe crear el modulo de base de datos."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 9, 9, 15, 15, 15, 18]
    error_message = "El backend debe comenzar en y=3 cuando no hay frontend."
  }

  assert {
    condition     = alltrue([for widget in slice(jsondecode(module.dashboard.dashboard_body).widgets, 5, 8) : widget.properties.region == "eu-west-1" && length(widget.properties.annotations.alarms) == 1])
    error_message = "Cada alarma backend debe ocupar un widget independiente en la region de la aplicacion."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(module.dashboard.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
      ]) && alltrue([
      for widget in jsondecode(module.dashboard.dashboard_body).widgets :
      !can(widget.properties.metrics) if try(length(widget.properties.annotations.alarms) > 0, false)
    ])
    error_message = "Cada widget metric debe declarar region y una fuente valida; las alarmas deben ser anotaciones independientes."
  }

  assert {
    condition = alltrue(flatten([
      for i, widget in module.dashboard.dashboard_layout : [
        for j, other in module.dashboard.dashboard_layout :
        widget.y + widget.height <= other.y || other.y + other.height <= widget.y || widget.x + widget.width <= other.x || other.x + other.width <= widget.x
        if j > i
      ]
    ]))
    error_message = "Los widgets del dashboard backend no deben solaparse."
  }
}

run "dashboard_backend_con_rds_sin_alarmas" {
  command = plan

  override_resource {
    target          = module.database[0].aws_db_instance.this
    override_during = plan
    values = {
      identifier = "releasy-tenant-demo-api-demo-db"
      address    = "api-demo-db.example.com"
      port       = 5432
    }
  }

  override_resource {
    target          = module.database[0].aws_cloudwatch_log_group.postgresql
    override_during = plan
    values          = { name = "/aws/rds/instance/releasy-tenant-demo-api-demo-db/postgresql" }
  }

  variables {
    tenant_slug    = "tenant-demo"
    app_name       = "api-demo"
    region         = "eu-west-1"
    backend_alarms = false
    database       = true
  }

  assert {
    condition     = length(module.observability.alarm_arns) == 0 && length(module.database[0].alarm_arns) == 0
    error_message = "Al desactivar alarmas no deben quedar ARN ni widgets de estado."
  }

  assert {
    condition     = length(module.database) == 1 && startswith(output.dashboard_name, "releasy-")
    error_message = "La base de datos opcional debe integrarse sin eliminar el dashboard."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 9, 9, 18, 24, 24, 24, 30, 30, 39]
    error_message = "RDS debe comenzar inmediatamente despues del bloque backend reservado."
  }

  assert {
    condition = alltrue([
      for widget in jsondecode(module.dashboard.dashboard_body).widgets :
      try(trimspace(widget.properties.region) != "", false) && (
        try(length(widget.properties.metrics) > 0, false) ||
        try(trimspace(widget.properties.insightRule) != "", false) ||
        try(length(widget.properties.annotations.alarms) == 1, false)
      ) if widget.type == "metric"
      ]) && alltrue([
      for widget in jsondecode(module.dashboard.dashboard_body).widgets :
      !can(widget.properties.metrics) if try(length(widget.properties.annotations.alarms) > 0, false)
    ])
    error_message = "Cada widget metric debe declarar region y una fuente valida; las alarmas deben ser anotaciones independientes."
  }

  assert {
    condition = alltrue(flatten([
      for i, widget in module.dashboard.dashboard_layout : [
        for j, other in module.dashboard.dashboard_layout :
        widget.y + widget.height <= other.y || other.y + other.height <= widget.y || widget.x + widget.width <= other.x || other.x + other.width <= widget.x
        if j > i
      ]
    ]))
    error_message = "Los bloques backend y RDS no deben solaparse."
  }
}
