package com.releasy.infrastructure.adapters.dynamodb;

import com.releasy.domain.app.App;
import com.releasy.domain.app.DashboardRef;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

class AppItemTest {

    @Test
    void conservaUnaReferenciaCompleta() {
        App app = app(new DashboardRef("releasy-tenant-api-aabbccddeeff", "eu-west-1", "123456789012"));

        AppItem item = AppItem.from(app);
        App restored = item.toDomain();

        assertThat(restored.dashboard()).isEqualTo(app.dashboard());
        assertThat(item.getDashboardName()).isEqualTo(app.dashboard().dashboardName());
    }

    @Test
    void unElementoHistoricoSinAtributosDevuelveDashboardNulo() {
        AppItem item = AppItem.from(app(null));

        assertThat(item.toDomain().dashboard()).isNull();
    }

    @Test
    void unConjuntoParcialOInvalidoSeIgnora() {
        AppItem item = AppItem.from(app(null));
        item.setDashboardName("releasy-api");
        item.setDashboardRegion("region-invalida");

        assertThat(item.toDomain().dashboard()).isNull();
    }

    private static App app(DashboardRef dashboard) {
        return new App("a-1", "t-1", "api", "springboot-api", "acme/api", "master",
                Map.of(), Map.of(), "https://api.example.com", dashboard, Instant.EPOCH, Instant.EPOCH);
    }
}
