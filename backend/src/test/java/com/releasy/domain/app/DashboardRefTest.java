package com.releasy.domain.app;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class DashboardRefTest {

    @Test
    void aceptaUnaReferenciaCompleta() {
        DashboardRef ref = new DashboardRef("Api_PROD-01", "eu-west-1", "123456789012");

        assertThat(ref.dashboardName()).isEqualTo("Api_PROD-01");
    }

    @Test
    void rechazaNombreRegionOCuentaInvalidos() {
        for (String name : new String[]{"api#x", "api?x", "api x", "%2F"}) {
            assertThatThrownBy(() -> new DashboardRef(name, "eu-west-1", "123456789012"))
                    .isInstanceOf(IllegalArgumentException.class);
        }
        assertThatThrownBy(() -> new DashboardRef("releasy-api", "region", "123456789012"))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> new DashboardRef("releasy-api", "eu-west-1", "123"))
                .isInstanceOf(IllegalArgumentException.class);
    }
}
