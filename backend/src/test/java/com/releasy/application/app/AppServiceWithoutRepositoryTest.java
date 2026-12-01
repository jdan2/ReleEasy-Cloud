package com.releasy.application.app;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.releasy.application.app.AppService.NewApp;
import com.releasy.application.port.DeploymentOrchestrator;
import com.releasy.application.port.DeploymentOrchestrator.DeploymentRequest;
import com.releasy.application.port.GithubGateway;
import com.releasy.application.release.ReleaseLauncher;
import com.releasy.application.release.ReleaseService;
import com.releasy.application.shared.ConflictException;
import com.releasy.application.template.TemplateCatalog;
import com.releasy.application.tenant.TenantService;
import com.releasy.domain.app.App;
import com.releasy.domain.release.Release;
import com.releasy.domain.release.ReleaseStatus;
import com.releasy.domain.tenant.Tenant;
import com.releasy.infrastructure.adapters.memory.InMemoryAppRepository;
import com.releasy.infrastructure.adapters.memory.InMemoryReleaseRepository;
import com.releasy.infrastructure.adapters.memory.InMemoryTenantRepository;
import com.releasy.support.MutableClock;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.InputStream;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Plantillas sin código (postgresql, D-43): la app no tiene repositorio, no necesita GitHub y cada
 * release solo aplica la infraestructura.
 */
class AppServiceWithoutRepositoryTest {

    private static final Map<String, Object> OPTIONS = Map.of(
            "db_allowed_cidr", "203.0.113.10/32",
            "db_alarms", false,
            "db_instance_class", "db.t4g.micro",
            "db_storage_gb", 20,
            "db_multi_az", false,
            "db_backup_retention_days", "7",
            "log_retention_days", "14",
            "notification_email", "");

    private final MutableClock clock = new MutableClock(Instant.parse("2026-11-30T10:00:00Z"));
    private final InMemoryTenantRepository tenants = new InMemoryTenantRepository();
    private final InMemoryAppRepository apps = new InMemoryAppRepository();
    private final InMemoryReleaseRepository releases = new InMemoryReleaseRepository();
    private final List<DeploymentRequest> requests = new ArrayList<>();
    private ReleaseService releaseService;
    private AppService service;

    @BeforeEach
    void setUp() {
        releaseService = new ReleaseService(releases, apps, clock);
        DeploymentOrchestrator orchestrator = requests::add;
        ReleaseLauncher launcher = new ReleaseLauncher(releases, releaseService, orchestrator, new NoGithub(), clock);
        service = new AppService(apps, new TenantService(tenants, clock), loadCatalog(), new NoGithub(),
                launcher, releaseService, new AppUrlPolicy("apps.releasy.local"), clock);

        // Cuenta AWS conectada, GitHub sin conectar.
        Tenant tenant = Tenant.register("t-1", "Acme", "acme@example.com", "ext-123", clock.instant());
        tenants.save(tenant.withAws(tenant.aws().connect(
                "arn:aws:iam::123456789012:role/ReleEasyDeployRole", "123456789012", clock.instant()), clock.instant()));
    }

    @Test
    void creaLaAppSinRepositorioNiGithubYLanzaUnReleaseSinCommit() {
        App app = service.create("t-1", new NewApp("clientes-db", "postgresql", "acme/ignorado", "main", OPTIONS, Map.of()));

        assertThat(app.repository()).isNull();
        assertThat(app.branch()).isNull();
        assertThat(releases.findByAppId(app.id())).singleElement().satisfies(r -> {
            assertThat(r.commitSha()).isNull();
            assertThat(r.status()).isEqualTo(ReleaseStatus.PENDING);
        });
        // Step Functions recibe repository = null (se salta el build) y un commit de relleno.
        assertThat(requests).singleElement().satisfies(r -> {
            assertThat(r.repository()).isNull();
            assertThat(r.commitSha()).isEqualTo("none");
            assertThat(r.options()).containsEntry("db_allowed_cidr", "203.0.113.10/32");
        });
    }

    @Test
    void redesplegarSoloSiElUltimoReleaseFallo() {
        App app = service.create("t-1", new NewApp("clientes-db", "postgresql", null, null, OPTIONS, Map.of()));
        Release first = releases.findByAppId(app.id()).getFirst();

        assertThatThrownBy(() -> service.redeploy(app.id()))
                .isInstanceOf(ConflictException.class)
                .hasMessageContaining("infraestructura");

        releaseService.markFailed(app.id(), first.id(), "terraform apply falló");
        clock.advance(Duration.ofMinutes(1));
        Release retry = service.redeploy(app.id());

        assertThat(retry.id()).isNotEqualTo(first.id());
        assertThat(retry.commitSha()).isNull();
        assertThat(requests).hasSize(2);
    }

    private static TemplateCatalog loadCatalog() {
        try (InputStream json = AppServiceWithoutRepositoryTest.class.getResourceAsStream("/catalog/templates.json")) {
            return TemplateCatalog.load(json, new ObjectMapper());
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    /** GitHub no debe usarse en este flujo: cualquier llamada hace fallar la prueba. */
    private static class NoGithub implements GithubGateway {
        @Override
        public UserAuthorization authorizeUser(String code) {
            throw new AssertionError("No debe llamarse a GitHub");
        }

        @Override
        public List<Repository> repositories(long installationId) {
            throw new AssertionError("No debe llamarse a GitHub");
        }

        @Override
        public Optional<Commit> branchHead(long installationId, String repository, String branch) {
            throw new AssertionError("No debe llamarse a GitHub");
        }
    }
}
