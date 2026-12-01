package com.releasy.application.port;

import java.util.Map;

/**
 * Puerto hacia el motor de despliegue (Step Functions + CodeBuild).
 *
 * <p>Implementaciones: {@code StepFunctionsDeploymentOrchestrator} (modo real), que arranca la
 * máquina de estados, y {@code MockDeploymentOrchestrator} (modo mock), que simula su avance.
 *
 * <p>En modo real, quien actualiza el estado del release (y la URL de la app) en DynamoDB es la propia
 * máquina de estados, no la API (D-44).
 */
public interface DeploymentOrchestrator {

    /**
     * Arranca el despliegue de un release. El nombre de la ejecución es {@code releaseId}, de modo que
     * una misma petición no puede arrancar dos ejecuciones.
     */
    void startDeployment(DeploymentRequest request);

    /**
     * Datos que recibe la máquina de estados como entrada (se serializa a JSON tal cual). CodeBuild
     * asume {@code tenantRoleArn} con {@code externalId} para desplegar en la cuenta del cliente.
     *
     * <p>{@code githubToken} es un token de solo lectura del repositorio de la app, válido una hora, con el
     * que el build lo clona (D-44); vale {@value #NO_VALUE} si no hay repositorio o no se pudo obtener
     * (CodeBuild no admite variables nulas). {@link #toString()} lo oculta para que no acabe en los logs.
     */
    record DeploymentRequest(
            String releaseId,
            String tenantId,
            String appId,
            String appName,
            String accountId,
            String tenantRoleArn,
            String externalId,
            String repository,
            String branch,
            String commitSha,
            String commitMessage,
            String templateId,
            Map<String, Object> options,
            String githubToken) {

        /** Valor de las variables sin dato (p. ej. {@code commitSha} o {@code githubToken} sin repositorio). */
        public static final String NO_VALUE = "none";

        @Override
        public String toString() {
            return "DeploymentRequest[releaseId=" + releaseId + ", tenantId=" + tenantId + ", appId=" + appId
                    + ", templateId=" + templateId + ", repository=" + repository + ", commitSha=" + commitSha
                    + ", githubToken=" + (NO_VALUE.equals(githubToken) ? NO_VALUE : "***") + "]";
        }
    }
}
