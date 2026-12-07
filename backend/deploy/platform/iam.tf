# -----------------------------------------------------------------------------
# Roles IAM de la plataforma: CodeBuild (uno para el build y otro para el deploy) y
# Step Functions.
#
# Build y deploy tienen roles distintos (D-44). El build ejecuta codigo del cliente
# (aunque sea dentro de contenedores sin credenciales), asi que su rol es el minimo:
# subir el dist a artifacts/ y asumir el rol del cliente con su External ID. Solo el
# deploy, que no ejecuta codigo del cliente, puede leer y escribir los estados de
# Terraform, donde hay datos sensibles (p. ej. la contrasena de la base de datos).
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}

data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
    # Solo los proyectos de esta cuenta (evita el "confused deputy" entre cuentas).
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

# Asumir el rol de despliegue en la cuenta del cliente. El recurso es cualquier rol
# llamado ReleEasyDeployRole en cualquier cuenta; la confianza real la impone la
# politica del propio rol del cliente (cuenta de la plataforma + External ID).
data "aws_iam_policy_document" "assume_tenant_role" {
  statement {
    sid       = "AssumeTenantRole"
    actions   = ["sts:AssumeRole"]
    resources = ["arn:aws:iam::*:role/ReleEasyDeployRole"]
  }
}

# =============================================================================
# Rol del proyecto releasy-build
# =============================================================================
resource "aws_iam_role" "codebuild_build" {
  name               = "releasy-codebuild-build"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "codebuild_build" {
  source_policy_documents = [data.aws_iam_policy_document.assume_tenant_role.json]

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.codebuild_build.arn}:*"]
  }

  # Solo escribir el dist del front (artifacts/<tenant>/<app>/<release>/dist.tgz).
  statement {
    sid       = "PutArtifacts"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.state.arn}/artifacts/*"]
  }
}

resource "aws_iam_role_policy" "codebuild_build" {
  name   = "releasy-codebuild-build"
  role   = aws_iam_role.codebuild_build.id
  policy = data.aws_iam_policy_document.codebuild_build.json
}

# =============================================================================
# Rol del proyecto releasy-deploy
# =============================================================================
resource "aws_iam_role" "codebuild_deploy" {
  name               = "releasy-codebuild-deploy"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "codebuild_deploy" {
  source_policy_documents = [data.aws_iam_policy_document.assume_tenant_role.json]

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.codebuild_deploy.arn}:*"]
  }

  # Estados de Terraform (tenants/<tenant>/<app>/terraform.tfstate) y su bloqueo (.tflock).
  statement {
    sid       = "TerraformState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/tenants/*"]
  }

  statement {
    sid       = "ListTerraformState"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["tenants/*"]
    }
  }

  # Leer el dist que dejo el build.
  statement {
    sid       = "GetArtifacts"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.state.arn}/artifacts/*"]
  }
}

resource "aws_iam_role_policy" "codebuild_deploy" {
  name   = "releasy-codebuild-deploy"
  role   = aws_iam_role.codebuild_deploy.id
  policy = data.aws_iam_policy_document.codebuild_deploy.json
}

# =============================================================================
# Rol de Step Functions
# Arranca y vigila los proyectos de CodeBuild y escribe el estado de los releases
# (RUNNING, SUCCEEDED o FAILED) y la URL de la app en DynamoDB (D-44).
# =============================================================================
data "aws_iam_policy_document" "sfn_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "sfn" {
  name               = "releasy-stepfunctions"
  assume_role_policy = data.aws_iam_policy_document.sfn_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "sfn" {
  statement {
    sid = "RunCodeBuild"
    actions = [
      "codebuild:StartBuild",
      "codebuild:StopBuild",
      "codebuild:BatchGetBuilds",
    ]
    resources = [aws_codebuild_project.build.arn, aws_codebuild_project.deploy.arn]
  }

  # Step Functions usa reglas de EventBridge para esperar a que CodeBuild y la ejecucion
  # hija de parseo terminen (patron .sync).
  statement {
    sid = "SynchronousTasks"
    actions = [
      "events:PutTargets",
      "events:PutRule",
      "events:DescribeRule",
    ]
    resources = [
      "arn:aws:events:${var.region}:${local.account_id}:rule/StepFunctionsGetEventForCodeBuildStartBuildRule",
      "arn:aws:events:${var.region}:${local.account_id}:rule/StepFunctionsGetEventsForStepFunctionsExecutionRule",
    ]
  }

  # El parseo se ejecuta como un flujo hijo de la misma maquina. De ese modo, un
  # States.StringToJson invalido termina la ejecucion hija y el padre puede capturarlo.
  statement {
    sid       = "ParseDeployResult"
    actions   = ["states:StartExecution"]
    resources = ["arn:${data.aws_partition.current.partition}:states:${var.region}:${local.account_id}:stateMachine:releasy-deploy"]
  }

  statement {
    sid       = "WaitForParsedDeployResult"
    actions   = ["states:DescribeExecution", "states:StopExecution"]
    resources = ["arn:${data.aws_partition.current.partition}:states:${var.region}:${local.account_id}:execution:releasy-deploy:*"]
  }

  # Estado de los releases y resultado del despliegue de las apps.
  statement {
    sid       = "ReleaseStatus"
    actions   = ["dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.releases.arn, aws_dynamodb_table.apps.arn]
  }

  # Las APIs de entrega de CloudWatch Logs usadas por Step Functions no admiten
  # permisos a nivel de recurso.
  statement {
    sid = "LogDelivery"
    actions = [
      "logs:CreateLogDelivery",
      "logs:GetLogDelivery",
      "logs:UpdateLogDelivery",
      "logs:DeleteLogDelivery",
      "logs:ListLogDeliveries",
      "logs:PutResourcePolicy",
      "logs:DescribeResourcePolicies",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "sfn" {
  name   = "releasy-stepfunctions"
  role   = aws_iam_role.sfn.id
  policy = data.aws_iam_policy_document.sfn.json
}
