# -----------------------------------------------------------------------------
# Maquina de estados del despliegue. La arranca la API (StepFunctionsDeployment
# Orchestrator) con el DeploymentRequest serializado como entrada:
#   RUNNING -> [build (CodeBuild), si hay repositorio] -> deploy (CodeBuild)
#           -> URL de la app y release SUCCEEDED, o release FAILED si algo falla.
#
# La definicion vive en pipelines/state-machine.asl.json (unica copia) y aqui solo se
# rellenan los nombres reales de los proyectos de CodeBuild y de las tablas (D-44).
# -----------------------------------------------------------------------------

resource "aws_sfn_state_machine" "deploy" {
  name     = "releasy-deploy"
  role_arn = aws_iam_role.sfn.arn
  tags     = var.tags

  definition = templatefile("${path.module}/../pipelines/state-machine.asl.json", {
    build_project  = aws_codebuild_project.build.name
    deploy_project = aws_codebuild_project.deploy.name
    releases_table = aws_dynamodb_table.releases.name
    apps_table     = aws_dynamodb_table.apps.name
  })
}
