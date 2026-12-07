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

run "dashboard_backend_sin_rds" {
  command = plan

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
    condition     = [for widget in module.dashboard.dashboard_layout : widget.y] == [0, 3, 3, 9, 9, 15, 18]
    error_message = "El backend debe comenzar en y=3 cuando no hay frontend."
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
