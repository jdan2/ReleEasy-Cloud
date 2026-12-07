package com.releasy.infrastructure.adapters.mock;

import com.releasy.application.port.DeploymentOrchestrator;
import com.releasy.application.release.ReleaseService;
import com.releasy.domain.app.DashboardRef;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.TaskScheduler;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.HexFormat;

/**
 * Simula la máquina de estados (build en CodeBuild seguido de deploy con Terraform):
 *
 * <ul>
 *   <li>tras {@code startDelay}, el release pasa a {@code RUNNING};</li>
 *   <li>tras {@code duration} más, pasa a {@code SUCCEEDED} con una URL de CloudFront ficticia.</li>
 * </ul>
 *
 * <p>Para la demo de errores, si el mensaje del commit contiene {@code [fail]} el release termina en
 * {@code FAILED}.
 */
public class MockDeploymentOrchestrator implements DeploymentOrchestrator {

    private static final Logger log = LoggerFactory.getLogger(MockDeploymentOrchestrator.class);
    static final String FAIL_MARKER = "[fail]";

    private final TaskScheduler scheduler;
    private final ReleaseService releaseService;
    private final Clock clock;
    private final Duration startDelay;
    private final Duration duration;
    private final String region;

    public MockDeploymentOrchestrator(TaskScheduler scheduler, ReleaseService releaseService, Clock clock,
                                      Duration startDelay, Duration duration, String region) {
        this.scheduler = scheduler;
        this.releaseService = releaseService;
        this.clock = clock;
        this.startDelay = startDelay;
        this.duration = duration;
        this.region = region;
    }

    @Override
    public void startDeployment(DeploymentRequest request) {
        Instant runningAt = clock.instant().plus(startDelay);
        scheduler.schedule(() -> safely(request, () -> start(request, runningAt.plus(duration))), runningAt);
        log.info("[mock] Ejecución simulada {} programada para la aplicación {}", request.releaseId(), request.appId());
    }

    private void start(DeploymentRequest request, Instant finishAt) {
        releaseService.markRunning(request.appId(), request.releaseId());
        scheduler.schedule(() -> safely(request, () -> finish(request)), finishAt);
    }

    private void finish(DeploymentRequest request) {
        if (request.commitMessage() != null && request.commitMessage().contains(FAIL_MARKER)) {
            releaseService.markFailed(request.appId(), request.releaseId(),
                    "Fallo simulado en el build: el mensaje del commit contiene " + FAIL_MARKER);
        } else {
            DashboardRef dashboard = new DashboardRef(fakeDashboardName(request), region, request.accountId());
            releaseService.markSucceeded(request.appId(), request.releaseId(), fakeCloudFrontUrl(request), dashboard);
        }
    }

    private static void safely(DeploymentRequest request, Runnable step) {
        try {
            step.run();
        } catch (RuntimeException e) {
            log.warn("[mock] Error avanzando el release {}", request.releaseId(), e);
        }
    }

    /** Nombre de dashboard estable y compatible con el modulo Terraform. */
    private static String fakeDashboardName(DeploymentRequest request) {
        String identity = request.tenantId() + "-" + request.appName();
        String hash = sha256(request.tenantId() + "/" + request.appName()).substring(0, 12);
        return "releasy-" + identity.substring(0, Math.min(identity.length(), 233)) + "-" + hash;
    }

    /** URL estable por aplicación, con el formato de un dominio de CloudFront. */
    private static String fakeCloudFrontUrl(DeploymentRequest request) {
        return "https://d" + sha256(request.tenantId() + "/" + request.appId()).substring(0, 13)
                + ".cloudfront.net";
    }

    private static String sha256(String value) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(hash);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
