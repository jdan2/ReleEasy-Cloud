mock_provider "aws" {}
mock_provider "random" {}

override_data {
  target = module.network.data.aws_availability_zones.available
  values = { names = ["eu-west-1a", "eu-west-1b"] }
}

run "dashboard_postgresql_con_alarmas" {
  command = plan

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
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 3, 9, 9, 15, 18]
    error_message = "RDS debe comenzar en y=3 cuando es el unico bloque."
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
