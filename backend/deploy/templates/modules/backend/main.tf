# -----------------------------------------------------------------------------
# Backend en EC2 + Auto Scaling + ALB (D-23). Un contenedor por instancia.
#
# El ALB nunca queda abierto a internet (D-44):
#   - api_exposure = "alb": publico, pero su security group solo admite la lista de
#     prefijos de CloudFront y el listener exige una cabecera secreta que solo conoce
#     CloudFront. Asi la API se sirve siempre por HTTPS (certificado de CloudFront).
#     La distribucion la crea este modulo (create_api_distribution) o el modulo
#     frontend en la plantilla combinada.
#   - api_exposure = "api_gateway": interno, solo alcanzable desde el VPC Link.
# -----------------------------------------------------------------------------

data "aws_region" "current" {}

locals {
  alb_internal   = var.api_exposure == "api_gateway"
  use_api_gw     = var.api_exposure == "api_gateway"
  via_cloudfront = var.api_exposure == "alb"
  autoscale      = var.max_instances > var.min_instances

  # Los nombres de ALB y target group admiten 32 caracteres y no pueden acabar en guion.
  # Se recorta el prefijo y se anade un hash corto para que dos apps no colisionen.
  short_name = "${trimsuffix(substr(var.name_prefix, 0, 22), "-")}-${substr(sha1(var.name_prefix), 0, 5)}"

  # Cabecera que CloudFront anade en cada peticion al ALB (ver aws_lb_listener_rule).
  origin_header_name = "X-Releasy-Origin-Verify"
}

# --- Registro de imagenes (ECR) ---
# El pipeline de build crea el repositorio si no existe (para poder subir la imagen
# antes del primer apply) y la plantilla lo adopta con un bloque import (D-44).
resource "aws_ecr_repository" "app" {
  name                 = var.name_prefix
  image_tag_mutability = "MUTABLE"
  force_delete         = true
  image_scanning_configuration {
    scan_on_push = true
  }
  tags = var.tags
}

# Conserva solo las ultimas imagenes: cada commit publica una nueva.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conservar las ultimas ${var.ecr_images_to_keep} imagenes"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = var.ecr_images_to_keep
      }
      action = { type = "expire" }
    }]
  })
}

# --- Rol de instancia: leer de ECR, enviar logs y (opcional) X-Ray ---
data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "instance" {
  name               = "${var.name_prefix}-ec2"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "ecr" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_role_policy_attachment" "cloudwatch" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "xray" {
  count      = var.enable_xray ? 1 : 0
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

# Lectura del secreto de la base de datos (solo ese secreto, solo si hay BD).
resource "aws_iam_role_policy" "db_secret" {
  count = var.enable_database ? 1 : 0
  name  = "${var.name_prefix}-db-secret"
  role  = aws_iam_role.instance.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = var.db_secret_arn
    }]
  })
}

resource "aws_iam_instance_profile" "instance" {
  name = "${var.name_prefix}-ec2"
  role = aws_iam_role.instance.name
  tags = var.tags
}

# --- Security groups ---
# Rangos de IP desde los que CloudFront se conecta a los origenes (lista gestionada por AWS).
data "aws_ec2_managed_prefix_list" "cloudfront" {
  count = local.via_cloudfront ? 1 : 0
  name  = "com.amazonaws.global.cloudfront.origin-facing"
}

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-alb"
  description = "Entrada al ALB del backend: solo CloudFront o el VPC Link de API Gateway"
  vpc_id      = var.vpc_id

  # Modo alb: solo las IP de CloudFront.
  dynamic "ingress" {
    for_each = local.via_cloudfront ? [1] : []
    content {
      description     = "HTTP desde CloudFront"
      from_port       = 80
      to_port         = 80
      protocol        = "tcp"
      prefix_list_ids = [data.aws_ec2_managed_prefix_list.cloudfront[0].id]
    }
  }

  # Modo api_gateway: el VPC Link usa este mismo security group.
  dynamic "ingress" {
    for_each = local.use_api_gw ? [1] : []
    content {
      description = "HTTP desde el VPC Link de API Gateway"
      from_port   = 80
      to_port     = 80
      protocol    = "tcp"
      self        = true
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}-alb-sg" })
}

resource "aws_security_group" "instance" {
  name        = "${var.name_prefix}-instance"
  description = "Instancias del backend; solo aceptan trafico del ALB"
  vpc_id      = var.vpc_id

  ingress {
    description     = "Trafico del ALB al contenedor"
    from_port       = var.container_port
    to_port         = var.container_port
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # Salida a internet (por el NAT): ECR, Secrets Manager, CloudWatch y paquetes del sistema.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}-instance-sg" })
}

# --- AMI base: Amazon Linux 2023 estandar ---
# El patron "al2023-ami-2023.*" excluye la variante minimal, que no trae la AWS CLI
# que el user-data necesita para autenticarse contra ECR.
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# --- user-data: instala Docker, autentica contra ECR y arranca el contenedor ---
locals {
  user_data = base64encode(templatefile("${path.module}/user-data.sh.tftpl", {
    aws_region      = data.aws_region.current.name
    container_image = var.container_image
    container_port  = var.container_port
    # Las variables de entorno viajan como JSON en base64 (sin caracteres especiales para
    # el shell) y el user-data las escribe en un env-file: un valor con espacios, comillas
    # o ";" no puede romper ni inyectar comandos en el script (D-44).
    env_vars_b64  = base64encode(jsonencode(var.env_vars))
    log_group     = var.log_group_name
    enable_xray   = var.enable_xray
    db_secret_arn = var.enable_database ? var.db_secret_arn : ""
  }))
}

resource "aws_launch_template" "app" {
  name_prefix   = "${var.name_prefix}-"
  image_id      = data.aws_ami.al2023.id
  instance_type = var.instance_type
  user_data     = local.user_data

  iam_instance_profile {
    arn = aws_iam_instance_profile.instance.arn
  }

  vpc_security_group_ids = [aws_security_group.instance.id]

  # IMDSv2 obligatorio (evita el robo de credenciales por SSRF). Salto 2 para que el
  # contenedor, detras del puente de Docker, tambien pueda usar el SDK de AWS.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # Disco raiz cifrado.
  block_device_mappings {
    device_name = data.aws_ami.al2023.root_device_name
    ebs {
      volume_size           = var.root_volume_gb
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  monitoring {
    enabled = var.detailed_monitoring
  }

  tag_specifications {
    resource_type = "instance"
    tags          = merge(var.tags, { Name = var.name_prefix })
  }

  lifecycle {
    create_before_destroy = true
  }
}

# --- ALB + target group + listener ---
resource "aws_lb" "app" {
  name                       = "${local.short_name}-alb"
  internal                   = local.alb_internal
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = local.alb_internal ? var.private_subnet_ids : var.public_subnet_ids
  drop_invalid_header_fields = true
  tags                       = var.tags
}

resource "aws_lb_target_group" "app" {
  name     = "${local.short_name}-tg"
  port     = var.container_port
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  # Tiempo para que termine de atender peticiones en curso al retirar una instancia.
  deregistration_delay = 30

  health_check {
    path                = var.health_check_path
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  tags = var.tags
}

# Secreto compartido entre CloudFront y el ALB. Sin caracteres especiales: en las
# condiciones del ALB, "*" y "?" son comodines.
resource "random_password" "origin" {
  count   = local.via_cloudfront ? 1 : 0
  length  = 40
  special = false
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  # Detras de CloudFront, lo que no trae la cabecera secreta se rechaza con 403.
  default_action {
    type             = local.via_cloudfront ? "fixed-response" : "forward"
    target_group_arn = local.via_cloudfront ? null : aws_lb_target_group.app.arn

    dynamic "fixed_response" {
      for_each = local.via_cloudfront ? [1] : []
      content {
        content_type = "text/plain"
        message_body = "Acceso directo no permitido."
        status_code  = "403"
      }
    }
  }
}

resource "aws_lb_listener_rule" "from_cloudfront" {
  count        = local.via_cloudfront ? 1 : 0
  listener_arn = aws_lb_listener.http.arn
  priority     = 1

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }

  condition {
    http_header {
      http_header_name = local.origin_header_name
      values           = [random_password.origin[0].result]
    }
  }
}

# --- Auto Scaling Group con instance refresh (despliegue escalonado + rollback) ---
resource "aws_autoscaling_group" "app" {
  name                = var.name_prefix
  min_size            = var.min_instances
  max_size            = var.max_instances
  desired_capacity    = var.min_instances
  vpc_zone_identifier = var.private_subnet_ids
  target_group_arns   = [aws_lb_target_group.app.arn]
  health_check_type   = "ELB"
  enabled_metrics     = ["GroupInServiceInstances"]
  metrics_granularity = "1Minute"
  # Instalar Docker, descargar la imagen y arrancar Spring Boot lleva unos minutos.
  health_check_grace_period = 300

  # Version concreta (no "$Latest"): asi cada cambio de imagen o de configuracion cambia
  # el ASG y dispara el instance refresh. Con "$Latest" Terraform no veia ningun cambio
  # y las instancias seguian con la imagen anterior (D-44).
  launch_template {
    id      = aws_launch_template.app.id
    version = aws_launch_template.app.latest_version
  }

  # Despliegue escalonado: al cambiar la version, renueva las instancias poco a poco
  # y vuelve atras si las nuevas no superan el health check.
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
      instance_warmup        = 300
      auto_rollback          = true
    }
  }

  dynamic "tag" {
    for_each = merge(var.tags, { Name = var.name_prefix })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
}

# --- Autoescalado por CPU (solo si max > min) ---
resource "aws_autoscaling_policy" "cpu" {
  count                  = local.autoscale ? 1 : 0
  name                   = "${var.name_prefix}-cpu"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_target
  }
}

# --- API Gateway opcional (HTTP API) delante del ALB interno ---
resource "aws_apigatewayv2_api" "app" {
  count         = local.use_api_gw ? 1 : 0
  name          = "${var.name_prefix}-api"
  protocol_type = "HTTP"
  tags          = var.tags
}

resource "aws_apigatewayv2_integration" "app" {
  count              = local.use_api_gw ? 1 : 0
  api_id             = aws_apigatewayv2_api.app[0].id
  integration_type   = "HTTP_PROXY"
  integration_method = "ANY"
  integration_uri    = aws_lb_listener.http.arn
  connection_type    = "VPC_LINK"
  connection_id      = aws_apigatewayv2_vpc_link.app[0].id
}

resource "aws_apigatewayv2_route" "app" {
  count     = local.use_api_gw ? 1 : 0
  api_id    = aws_apigatewayv2_api.app[0].id
  route_key = "ANY /{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.app[0].id}"
}

resource "aws_apigatewayv2_vpc_link" "app" {
  count              = local.use_api_gw ? 1 : 0
  name               = "${var.name_prefix}-vpclink"
  security_group_ids = [aws_security_group.alb.id]
  subnet_ids         = var.private_subnet_ids
  tags               = var.tags
}

resource "aws_apigatewayv2_stage" "app" {
  count       = local.use_api_gw ? 1 : 0
  api_id      = aws_apigatewayv2_api.app[0].id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.api_throttle_rps
    throttling_burst_limit = var.api_throttle_rps * 2
  }

  tags = var.tags
}
