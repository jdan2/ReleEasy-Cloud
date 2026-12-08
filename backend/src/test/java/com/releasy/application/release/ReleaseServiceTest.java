package com.releasy.application.release;

import com.releasy.domain.app.App;
import com.releasy.domain.app.DashboardRef;
import com.releasy.domain.release.Release;
import com.releasy.infrastructure.adapters.memory.InMemoryAppRepository;
import com.releasy.infrastructure.adapters.memory.InMemoryReleaseRepository;
import com.releasy.support.MutableClock;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

class ReleaseServiceTest {

    @Test
    void guardaUrlYDashboardJuntosAlCompletarElReleaseMock() {
        MutableClock clock = new MutableClock(Instant.parse("2026-10-20T10:00:00Z"));
        InMemoryAppRepository apps = new InMemoryAppRepository();
        InMemoryReleaseRepository releases = new InMemoryReleaseRepository();
        apps.save(new App("a-1", "t-1", "api", "springboot-api", "acme/api", "master",
                Map.of(), Map.of(), "https://provisional", null, clock.instant(), clock.instant()));
        releases.save(Release.pending("r-1", "a-1", "t-1", "a".repeat(40), "commit", clock.instant()).start(clock.instant()));
        ReleaseService service = new ReleaseService(releases, apps, clock);
        DashboardRef dashboard = new DashboardRef("releasy-t-1-api-aabbccddeeff", "eu-west-1", "123456789012");

        service.markSucceeded("a-1", "r-1", "https://api.example.com", dashboard);

        App saved = apps.findById("a-1").orElseThrow();
        assertThat(saved.url()).isEqualTo("https://api.example.com");
        assertThat(saved.dashboard()).isEqualTo(dashboard);
    }
}
