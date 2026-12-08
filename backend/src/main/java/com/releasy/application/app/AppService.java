package com.releasy.application.app;

import com.fasterxml.jackson.databind.JsonNode;
import com.releasy.application.shared.ConflictException;
import com.releasy.application.shared.InvalidRequestException;
import com.releasy.application.shared.NotFoundException;
import com.releasy.application.github.GithubConnectionService;
import com.releasy.application.port.GithubGateway;
import com.releasy.application.port.GithubGateway.Commit;
import com.releasy.application.port.GithubGateway.Repository;
import com.releasy.application.release.ReleaseLauncher;
import com.releasy.application.release.ReleaseService;
import com.releasy.application.template.TemplateCatalog;
import com.releasy.application.tenant.TenantService;
import com.releasy.domain.app.App;
import com.releasy.domain.app.AppRepository;
import com.releasy.domain.release.Release;
import com.releasy.domain.shared.Ids;
import com.releasy.domain.tenant.Tenant;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.time.Clock;
import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;

/**
 * Casos de uso de aplicaciones.
 */
public class AppService {

    private static final Logger log = LoggerFactory.getLogger(AppService.class);
    /** Mismo formato que valida el portal: se usa en nombres de recursos AWS. */
    private static final Pattern APP_NAME = Pattern.compile("^[a-z][a-z0-9-]{2,19}$");

    private final AppRepository apps;
    private final TenantService tenantService;
    private final TemplateCatalog catalog;
    private final GithubGateway github;
    private final ReleaseLauncher launcher;
    private final ReleaseService releaseService;
    private final AppUrlPolicy urlPolicy;
    private final Clock clock;

    public AppService(AppRepository apps, TenantService tenantService, TemplateCatalog catalog, GithubGateway github,
                      ReleaseLauncher launcher, ReleaseService releaseService, AppUrlPolicy urlPolicy, Clock clock) {
        this.apps = apps;
        this.tenantService = tenantService;
        this.catalog = catalog;
        this.github = github;
        this.launcher = launcher;
        this.releaseService = releaseService;
        this.urlPolicy = urlPolicy;
        this.clock = clock;
    }

    /**
     * Crea una aplicación y lanza el despliegue del último commit de la rama. Después, cada push a la
     * rama lanza otro (webhook).
     *
     * <p>Exige la cuenta AWS conectada y una plantilla del catálogo con opciones válidas. Si la plantilla
     * compila código, exige además GitHub conectado y que el repositorio y la rama estén en la
     * instalación del cliente. Las plantillas sin código (postgresql, D-43) no tienen repositorio: se
     * despliega solo la infraestructura.
     */
    public App create(String tenantId, NewApp request) {
        Tenant tenant = tenantService.get(tenantId);
        if (!tenant.aws().isConnected()) {
            throw new ConflictException("Conecta primero tu cuenta de AWS");
        }
        JsonNode template = catalog.find(request.templateId())
                .orElseThrow(() -> new InvalidRequestException("Plantilla desconocida: " + request.templateId()));
        String name = request.name() == null ? "" : request.name();
        if (!APP_NAME.matcher(name).matches()) {
            throw new InvalidRequestException("Nombre: 3-20 caracteres en minúsculas, dígitos o guiones; empieza por letra");
        }
        if (apps.findByTenantId(tenantId).stream().anyMatch(a -> a.name().equals(name))) {
            throw new ConflictException("Ya tienes una aplicación llamada '" + name + "'");
        }
        boolean withRepository = TemplateCatalog.needsRepository(template);
        Long installationId = null;
        String repositoryName = null;
        String branch = null;
        if (withRepository) {
            installationId = GithubConnectionService.requireInstallation(tenant);
            Repository repository = findRepository(installationId, request.repository());
            if (request.branch() == null || !repository.branches().contains(request.branch())) {
                throw new InvalidRequestException("La rama " + request.branch() + " no existe en " + repository.fullName());
            }
            repositoryName = repository.fullName().toLowerCase(Locale.ROOT);
            branch = request.branch();
        }
        Map<String, Object> options = catalog.knownOptions(template, request.options());
        List<String> errors = catalog.validateOptions(template, options);
        if (!errors.isEmpty()) {
            throw new InvalidRequestException(String.join(" ", errors));
        }

        Instant now = clock.instant();
        App app = apps.save(new App(Ids.newAppId(), tenantId, name, request.templateId(),
                repositoryName, branch, options,
                catalog.knownUsage(template, request.usage()), urlPolicy.provisionalUrl(name, tenant.slug()), null,
                now, now));
        if (withRepository) {
            deployLatestCommit(app, tenant, installationId);
        } else {
            launcher.launchInfrastructure(app, tenant);
        }
        return app;
    }

    private Repository findRepository(long installationId, String fullName) {
        return github.repositories(installationId).stream()
                .filter(r -> r.fullName().equalsIgnoreCase(fullName))
                .findFirst()
                .orElseThrow(() -> new InvalidRequestException(
                        "El repositorio " + fullName + " no está en tu instalación de GitHub"));
    }

    /** Primer despliegue. Si GitHub falla, la app queda creada y se desplegará con el siguiente push. */
    private void deployLatestCommit(App app, Tenant tenant, long installationId) {
        try {
            launchHead(app, tenant, installationId);
        } catch (RuntimeException e) {
            log.warn("No se pudo lanzar el primer despliegue de la aplicación {}", app.id(), e);
        }
    }

    /**
     * Redespliega a mano el último commit de la rama (por si el webhook no llegó o el release falló).
     * Un commit cuyo release falló se puede relanzar; uno ya en curso o desplegado con éxito, no. Sin
     * repositorio (D-43), vuelve a aplicar la infraestructura con la misma regla.
     */
    public Release redeploy(String appId) {
        App app = get(appId);
        Tenant tenant = tenantService.get(app.tenantId());
        if (!tenant.aws().isConnected()) {
            throw new ConflictException("Conecta primero tu cuenta de AWS");
        }
        if (!app.hasRepository()) {
            String releaseId = launcher.launchInfrastructure(app, tenant)
                    .orElseThrow(() -> new ConflictException(
                            "La infraestructura ya tiene un release en curso o desplegado correctamente."));
            return releaseService.get(appId, releaseId);
        }
        long installationId = GithubConnectionService.requireInstallation(tenant);
        String releaseId = launchHead(app, tenant, installationId)
                .orElseThrow(() -> new ConflictException("El último commit de la rama " + app.branch()
                        + " ya tiene un release en curso o desplegado correctamente. "
                        + "Haz un commit nuevo para desplegar otra vez."));
        return releaseService.get(appId, releaseId);
    }

    /** Lanza el último commit de la rama; vacío si ese commit ya tiene un release que no ha fallado. */
    private Optional<String> launchHead(App app, Tenant tenant, long installationId) {
        Commit head = github.branchHead(installationId, app.repository(), app.branch())
                .orElseThrow(() -> new InvalidRequestException("La rama " + app.branch() + " de "
                        + app.repository() + " no tiene commits que desplegar"));
        return launcher.launch(app, tenant, head.sha(), head.message());
    }

    public App get(String id) {
        return apps.findById(id).orElseThrow(() -> new NotFoundException("Aplicación", id));
    }

    public List<App> listByTenant(String tenantId) {
        tenantService.get(tenantId);
        return apps.findByTenantId(tenantId).stream()
                .sorted(Comparator.comparing(App::createdAt))
                .toList();
    }

    /**
     * Datos que envía el cliente para crear una app ({@code POST /api/me/apps}). {@code repository} y
     * {@code branch} se ignoran en las plantillas sin código.
     */
    public record NewApp(String name, String templateId, String repository, String branch,
                         Map<String, Object> options, Map<String, Object> usage) {
    }
}
