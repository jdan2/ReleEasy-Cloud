# -----------------------------------------------------------------------------
# Proyectos CodeBuild: build (construye y publica la imagen) y deploy (terraform apply).
# Los buildspec viven en backend/deploy/pipelines/. La entrada de cada build llega como
# variables de entorno desde Step Functions. Cada proyecto tiene su propio rol (D-44).
# -----------------------------------------------------------------------------

locals {
  # Imagen gestionada de CodeBuild con Docker y herramientas de build.
  codebuild_image = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
}

resource "aws_codebuild_project" "build" {
  name         = "releasy-build"
  description  = "Construye el codigo del cliente en el commit indicado y publica la imagen en ECR."
  service_role = aws_iam_role.codebuild_build.arn
  # Un build atascado no debe quedarse horas consumiendo minutos de CodeBuild.
  build_timeout = 30

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = local.codebuild_image
    type         = "LINUX_CONTAINER"
    # Necesario para Docker: el codigo del cliente se compila dentro de contenedores
    # sin las credenciales de la plataforma, y se construye su imagen (D-44).
    privileged_mode = true

    environment_variable {
      name  = "STATE_BUCKET"
      value = aws_s3_bucket.state.bucket
    }
  }

  source {
    type      = "NO_SOURCE"
    buildspec = file("${path.module}/../pipelines/buildspec-build.yml")
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.codebuild_build.name
    }
  }

  tags = var.tags
}

resource "aws_codebuild_project" "deploy" {
  name          = "releasy-deploy"
  description   = "Ejecuta terraform apply de la plantilla en la cuenta del cliente."
  service_role  = aws_iam_role.codebuild_deploy.arn
  build_timeout = 60 # crear una base de datos RDS puede llevar 15-20 minutos

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = local.codebuild_image
    type            = "LINUX_CONTAINER"
    privileged_mode = false

    environment_variable {
      name  = "STATE_BUCKET"
      value = aws_s3_bucket.state.bucket
    }
    # El deploy es NO_SOURCE: clona las plantillas Terraform de este repo publico (sin secretos).
    environment_variable {
      name  = "RELEASEY_REPO_URL"
      value = var.releasy_repo_url
    }
    environment_variable {
      name  = "RELEASEY_REPO_BRANCH"
      value = var.releasy_repo_branch
    }
  }

  source {
    type      = "NO_SOURCE"
    buildspec = file("${path.module}/../pipelines/buildspec-deploy.yml")
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.codebuild_deploy.name
    }
  }

  tags = var.tags
}
