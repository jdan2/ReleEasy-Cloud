mock_provider "aws" {}
mock_provider "aws" {
  alias = "us_east_1"
}
mock_provider "random" {}

override_resource {
  target = module.backend.aws_ecr_repository.app
  values = {
    name           = "releasy-tenant-demo-full-demo"
    arn            = "arn:aws:ecr:eu-west-1:123456789012:repository/releasy-tenant-demo-full-demo"
    repository_url = "123456789012.dkr.ecr.eu-west-1.amazonaws.com/releasy-tenant-demo-full-demo"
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
  target = module.frontend.data.aws_iam_policy_document.site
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
    arn        = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/releasy-full/123456"
    arn_suffix = "app/releasy-full/123456"
    dns_name   = "releasy-full.eu-west-1.elb.amazonaws.com"
  }
}

override_resource {
  target          = module.backend.aws_autoscaling_group.app
  override_during = plan
  values          = { name = "releasy-tenant-demo-full-demo" }
}

override_resource {
  target          = module.frontend.aws_cloudfront_distribution.site
  override_during = plan
  values = {
    id          = "EFULL123456"
    domain_name = "full-demo.cloudfront.net"
  }
}

override_resource {
  target          = module.observability.aws_cloudwatch_log_group.app
  override_during = plan
  values          = { name = "/releasy/releasy-tenant-demo-full-demo" }
}

run "dashboard_fullstack_sin_alarmas_ni_rds" {
  command = plan

  variables {
    tenant_slug    = "tenant-demo"
    app_name       = "full-demo"
    region         = "eu-west-1"
    front_alarms   = false
    backend_alarms = false
    database       = false
  }

  assert {
    condition     = startswith(output.dashboard_name, "releasy-") && output.dashboard_region == "eu-west-1"
    error_message = "La raiz debe exponer el nombre y la region del dashboard."
  }

  assert {
    condition     = length(module.frontend.alarm_arns) == 0 && length(module.observability.alarm_arns) == 0 && length(module.database) == 0
    error_message = "Fullstack sin alarmas ni RDS debe mantener vacias las composiciones opcionales."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 12, 12, 18, 18, 27]
    error_message = "Frontend y backend deben conservar bloques contiguos y deterministas."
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
    error_message = "Los bloques frontend y backend no deben solaparse."
  }
}

run "dashboard_fullstack_completo" {
  command = plan

  override_resource {
    target          = module.frontend.aws_cloudwatch_metric_alarm.error_rate_4xx[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:us-east-1:123456789012:alarm:releasy-full-4xx" }
  }

  override_resource {
    target          = module.frontend.aws_cloudwatch_metric_alarm.error_rate_5xx[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:us-east-1:123456789012:alarm:releasy-full-5xx" }
  }

  override_resource {
    target          = module.observability.aws_cloudwatch_metric_alarm.cpu[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-cpu" }
  }

  override_resource {
    target          = module.observability.aws_cloudwatch_metric_alarm.errors_5xx[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-5xx" }
  }

  override_resource {
    target          = module.observability.aws_cloudwatch_metric_alarm.latency[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-latency" }
  }

  override_resource {
    target          = module.database[0].aws_db_instance.this
    override_during = plan
    values = {
      identifier = "releasy-tenant-demo-full-demo-db"
      address    = "full-demo-db.example.com"
      port       = 5432
    }
  }

  override_resource {
    target          = module.database[0].aws_cloudwatch_log_group.postgresql
    override_during = plan
    values          = { name = "/aws/rds/instance/releasy-tenant-demo-full-demo-db/postgresql" }
  }

  override_resource {
    target          = module.database[0].aws_cloudwatch_metric_alarm.cpu[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-db-cpu" }
  }

  override_resource {
    target          = module.database[0].aws_cloudwatch_metric_alarm.storage[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-db-storage" }
  }

  override_resource {
    target          = module.database[0].aws_cloudwatch_metric_alarm.connections[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-full-db-connections" }
  }

  variables {
    tenant_slug        = "tenant-demo"
    app_name           = "full-demo"
    region             = "eu-west-1"
    front_alarms       = true
    backend_alarms     = true
    database           = true
    notification_email = "ops@example.com"
  }

  assert {
    condition     = length(module.database) == 1 && startswith(output.dashboard_name, "releasy-")
    error_message = "Fullstack completo debe integrar una sola base de datos y un dashboard."
  }

  assert {
    condition     = length(module.frontend.alarm_arns) == 2 && length(module.observability.alarm_arns) == 3 && length(module.database[0].alarm_arns) == 3
    error_message = "La composicion debe transportar 2, 3 y 3 alarmas por capa."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 9, 9, 12, 12, 18, 18, 24, 24, 24, 27, 33, 33, 33, 39, 39, 45, 45, 45, 48]
    error_message = "Los bloques frontend, backend y RDS deben ocupar filas contiguas."
  }

  assert {
    condition = alltrue([
      for widget in slice(jsondecode(module.dashboard.dashboard_body).widgets, 3, 5) : widget.properties.region == "us-east-1" && length(widget.properties.annotations.alarms) == 1
      ]) && alltrue([
      for widget in concat(slice(jsondecode(module.dashboard.dashboard_body).widgets, 9, 12), slice(jsondecode(module.dashboard.dashboard_body).widgets, 18, 21)) : widget.properties.region == "eu-west-1" && length(widget.properties.annotations.alarms) == 1
    ])
    error_message = "Las alarmas frontend deben usar us-east-1 y las de backend/RDS la region de la aplicacion."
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
    error_message = "Los widgets del dashboard fullstack no deben solaparse."
  }
}
