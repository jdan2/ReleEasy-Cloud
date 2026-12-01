package com.releasy.application.release;

import com.releasy.application.port.DeploymentOrchestrator;
import com.releasy.application.port.DeploymentOrchestrator.DeploymentRequest;
import com.releasy.application.port.GithubGateway;
import com.releasy.domain.app.App;
import com.releasy.domain.release.Release;
import com.releasy.domain.release.ReleaseRepository;
import com.releasy.domain.release.ReleaseStatus;
import com.releasy.domain.shared.Ids;
import com.releasy.domain.tenant.Tenant;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.time.Clock;
import java.util.Objects;
import java.util.Optional;

/**
 * Crea un release {@code PENDING} para un commit y arranca su despliegue. Lo usan el alta de una app
 * (último commit de la rama) y el webhook de GitHub (cada push a la rama). Las plantillas sin código
 * (D-43) usan {@link #launchInfrastructure}: un release sin commit que solo aplica Terraform.
 *
 * <p>Para que el pipeline pueda clonar repositorios privados, cada release lleva un token de GitHub de solo
 * lectura, limitado al repositorio de la app y válido una hora (D-44).
 */
public class ReleaseLauncher {

    private static final Logger log = LoggerFactory.getLogger(ReleaseLauncher.class);
    private static final int MAX_COMMIT_MESSAGE_LENGTH = 200;
    private static final String INFRASTRUCTURE_MESSAGE = "Aprovisionamiento de la infraestructura";
    /**
     * Valor de {@code commitSha} en la entrada de Step Functions cuando no hay commit: CodeBuild no
     * admite variables de entorno nulas. El release guarda {@code null}.
     */
    static final String NO_COMMIT = DeploymentRequest.NO_VALUE;

    private final ReleaseRepository releases;
    private final ReleaseService releaseService;
    private final DeploymentOrchestrator orchestrator;
    private final GithubGateway github;
    private final Clock clock;

    public ReleaseLauncher(ReleaseRepository releases, ReleaseService releaseService,
                           DeploymentOrchestrator orchestrator, GithubGateway github, Clock clock) {
        this.releases = releases;
        this.releaseService = releaseService;
        this.orchestrator = orchestrator;
        this.github = github;
        this.clock = clock;
    }

    /**
     * @return el ID del release creado, o vacío si no se creó: el cliente no tiene la cuenta AWS
     * conectada, o ese commit ya tiene un release que no ha fallado (p. ej. GitHub reenvió el evento)
     */
    public Optional<String> launch(App app, Tenant tenant, String commitSha, String commitMessage) {
        return start(app, tenant, commitSha, commitMessage);
    }

    /**
     * Lanza un release sin commit, que solo aplica la infraestructura (app sin repositorio, D-43).
     *
     * @return el ID del release, o vacío si ya hay uno en curso o desplegado correctamente
     */
    public Optional<String> launchInfrastructure(App app, Tenant tenant) {
        return start(app, tenant, null, INFRASTRUCTURE_MESSAGE);
    }

    private Optional<String> start(App app, Tenant tenant, String commitSha, String commitMessage) {
        if (!tenant.aws().isConnected()) {
            log.warn("No se despliega {} en la aplicación {}: el cliente no tiene la cuenta AWS conectada", commitSha, app.id());
            return Optional.empty();
        }
        boolean alreadyReleased = releases.findByAppId(app.id()).stream()
                .anyMatch(r -> Objects.equals(r.commitSha(), commitSha) && r.status() != ReleaseStatus.FAILED);
        if (alreadyReleased) {
            log.info("El commit {} ya tiene un release para la aplicación {}; se ignora", commitSha, app.id());
            return Optional.empty();
        }

        Release release = releases.save(Release.pending(Ids.newReleaseId(clock.instant()), app.id(), tenant.id(),
                commitSha, firstLine(commitMessage), clock.instant()));
        try {
            orchestrator.startDeployment(new DeploymentRequest(release.id(), tenant.id(), app.id(), app.name(),
                    tenant.aws().accountId(), tenant.aws().roleArn(), tenant.aws().externalId(), app.repository(),
                    app.branch(), commitSha == null ? NO_COMMIT : commitSha, release.commitMessage(),
                    app.templateId(), app.options(), cloneToken(app, tenant)));
            log.info("Release {} arrancado para la aplicación {} (commit {})", release.id(), app.id(),
                    commitSha == null ? "sin commit" : commitSha);
        } catch (RuntimeException e) {
            log.error("No se pudo arrancar el despliegue del release {}", release.id(), e);
            releaseService.markFailed(app.id(), release.id(), "No se pudo arrancar el despliegue: " + e.getMessage());
        }
        return Optional.of(release.id());
    }

    /**
     * Token con el que el build clona el repositorio. Si no se puede obtener, el release sigue adelante sin
     * token: un repositorio público se clona igual y, si es privado, el build falla con un error claro.
     */
    private String cloneToken(App app, Tenant tenant) {
        Long installationId = tenant.github().installationId();
        if (!app.hasRepository() || !tenant.github().isConnected() || installationId == null) {
            return DeploymentRequest.NO_VALUE;
        }
        try {
            return github.repositoryReadToken(installationId, app.repository()).orElse(DeploymentRequest.NO_VALUE);
        } catch (RuntimeException e) {
            log.warn("No se pudo obtener el token de GitHub para clonar {}: {}", app.repository(), e.getMessage());
            return DeploymentRequest.NO_VALUE;
        }
    }

    private static String firstLine(String message) {
        String line = message == null ? "" : message.lines().findFirst().orElse("");
        return line.length() > MAX_COMMIT_MESSAGE_LENGTH ? line.substring(0, MAX_COMMIT_MESSAGE_LENGTH) : line;
    }
}
