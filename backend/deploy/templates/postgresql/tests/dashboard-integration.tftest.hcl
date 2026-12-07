mock_provider "aws" {}
mock_provider "random" {}

override_data {
  target = module.network.data.aws_availability_zones.available
  values = { names = ["eu-west-1a", "eu-west-1b"] }
}

override_resource {
  target          = module.database.aws_db_instance.this
  override_during = plan
  values = {
    identifier = "releasy-tenant-demo-datos-demo-db"
    address    = "datos-demo-db.example.com"
    port       = 5432
  }
}

override_resource {
  target          = module.database.aws_cloudwatch_log_group.postgresql
  override_during = plan
  values          = { name = "/aws/rds/instance/releasy-tenant-demo-datos-demo-db/postgresql" }
}

run "dashboard_postgresql_con_alarmas" {
  command = plan

  override_resource {
    target          = module.database.aws_cloudwatch_metric_alarm.cpu[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-datos-cpu" }
  }

  override_resource {
    target          = module.database.aws_cloudwatch_metric_alarm.storage[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-datos-storage" }
  }

  override_resource {
    target          = module.database.aws_cloudwatch_metric_alarm.connections[0]
    override_during = plan
    values          = { arn = "arn:aws:cloudwatch:eu-west-1:123456789012:alarm:releasy-datos-connections" }
  }

  variables {
    tenant_slug        = "tenant-demo"
    app_name           = "datos-demo"
    region             = "eu-west-1"
    db_allowed_cidr    = "203.0.113.10/32"
    db_alarms          = true
    notification_email = "ops@example.com"
  }

  assert {
    condition     = startswith(output.dashboard_name, "releasy-") && output.dashboard_region == "eu-west-1"
    error_message = "La raiz debe exponer el nombre y la region del dashboard."
  }

  assert {
    condition     = length(module.database.alarm_arns) == 3 && startswith(output.dashboard_name, "releasy-")
    error_message = "PostgreSQL debe integrar tres alarmas y un dashboard."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 3, 9, 9, 15, 15, 15, 18]
    error_message = "RDS debe comenzar en y=3 cuando es el unico bloque."
  }

  assert {
    condition     = alltrue([for widget in slice(jsondecode(module.dashboard.dashboard_body).widgets, 6, 9) : widget.properties.region == "eu-west-1" && length(widget.properties.annotations.alarms) == 1])
    error_message = "Cada alarma RDS debe ocupar un widget independiente en la region de la aplicacion."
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
    error_message = "Los widgets del dashboard PostgreSQL no deben solaparse."
  }
}

run "dashboard_postgresql_sin_alarmas" {
  command = plan

  variables {
    tenant_slug     = "tenant-demo"
    app_name        = "datos-demo"
    region          = "eu-west-1"
    db_allowed_cidr = "203.0.113.10/32"
    db_alarms       = false
  }

  assert {
    condition     = length(module.database.alarm_arns) == 0 && startswith(output.dashboard_name, "releasy-")
    error_message = "Al desactivar alarmas se conserva el dashboard con una lista vacia."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 3, 9, 9, 18]
    error_message = "PostgreSQL sin alarmas no debe reservar bloques frontend o backend."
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
    error_message = "Los widgets del dashboard PostgreSQL sin alarmas no deben solaparse."
  }
}
