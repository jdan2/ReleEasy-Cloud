mock_provider "aws" {}
mock_provider "aws" {
  alias = "us_east_1"
}

override_data {
  target = module.frontend.data.aws_iam_policy_document.site
  values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
}

run "dashboard_frontend_con_alarmas" {
  command = plan

  variables {
    tenant_slug        = "tenant-demo"
    app_name           = "portal-demo"
    region             = "eu-west-1"
    front_alarms       = true
    notification_email = "ops@example.com"
  }

  assert {
    condition     = startswith(output.dashboard_name, "releasy-") && output.dashboard_region == "eu-west-1"
    error_message = "La raiz debe exponer el nombre y la region del dashboard."
  }

  assert {
    condition     = length(module.frontend.alarm_arns) == 2
    error_message = "El frontend debe producir exactamente dos alarmas."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 9]
    error_message = "El bloque frontend debe comenzar justo despues del encabezado."
  }

  assert {
    condition = alltrue(flatten([
      for i, widget in module.dashboard.dashboard_layout : [
        for j, other in module.dashboard.dashboard_layout :
        widget.y + widget.height <= other.y || other.y + other.height <= widget.y || widget.x + widget.width <= other.x || other.x + other.width <= widget.x
        if j > i
      ]
    ]))
    error_message = "Los widgets del dashboard frontend no deben solaparse."
  }
}

run "dashboard_frontend_sin_alarmas" {
  command = plan

  variables {
    tenant_slug  = "tenant-demo"
    app_name     = "portal-demo"
    region       = "eu-west-1"
    front_alarms = false
  }

  assert {
    condition     = length(module.frontend.alarm_arns) == 0 && startswith(output.dashboard_name, "releasy-")
    error_message = "Al desactivar alarmas se conservan el dashboard y una lista de alarmas vacia."
  }

  assert {
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3]
    error_message = "El frontend sin alarmas no debe reservar filas de otros bloques."
  }

  assert {
    condition = alltrue(flatten([
      for i, widget in module.dashboard.dashboard_layout : [
        for j, other in module.dashboard.dashboard_layout :
        widget.y + widget.height <= other.y || other.y + other.height <= widget.y || widget.x + widget.width <= other.x || other.x + other.width <= widget.x
        if j > i
      ]
    ]))
    error_message = "Los widgets del dashboard frontend sin alarmas no deben solaparse."
  }
}
