package com.releasy.infrastructure.entrypoints.dto;

import com.releasy.domain.app.DashboardRef;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

/** Construye el deep link seguro a la consola regional de CloudWatch. */
public final class CloudWatchConsoleUrl {

    private CloudWatchConsoleUrl() {
    }

    public static String from(DashboardRef dashboard) {
        String encodedName = URLEncoder.encode(dashboard.dashboardName(), StandardCharsets.UTF_8)
                .replace("+", "%20");
        return "https://" + dashboard.region() + ".console.aws.amazon.com/cloudwatch/home?region="
                + dashboard.region() + "#dashboards:name=" + encodedName;
    }
}
