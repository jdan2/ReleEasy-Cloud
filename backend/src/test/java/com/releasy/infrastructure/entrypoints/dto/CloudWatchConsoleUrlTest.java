package com.releasy.infrastructure.entrypoints.dto;

import com.releasy.domain.app.DashboardRef;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

class CloudWatchConsoleUrlTest {

    @Test
    void construyeUnEnlaceHttpsAlHostRegionalSinUsarLaCuentaEnLaUrl() {
        DashboardRef ref = new DashboardRef("Api_PROD-01", "eu-west-1", "123456789012");

        String url = CloudWatchConsoleUrl.from(ref);

        assertThat(url).isEqualTo("https://eu-west-1.console.aws.amazon.com/cloudwatch/home?region=eu-west-1#dashboards:name=Api_PROD-01");
        assertThat(url).doesNotContain("123456789012");
    }
}
