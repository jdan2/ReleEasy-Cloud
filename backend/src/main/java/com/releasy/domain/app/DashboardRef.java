package com.releasy.domain.app;

import java.util.regex.Pattern;

/** Referencia completa a un dashboard de CloudWatch en la cuenta AWS del cliente. */
public record DashboardRef(String dashboardName, String region, String accountId) {

    private static final Pattern NAME = Pattern.compile("^[A-Za-z0-9_-]{1,255}$");
    private static final Pattern REGION = Pattern.compile("^[a-z]{2}(?:-[a-z0-9]+)+-[0-9]+$");
    private static final Pattern ACCOUNT_ID = Pattern.compile("^[0-9]{12}$");

    public DashboardRef {
        if (dashboardName == null || !NAME.matcher(dashboardName).matches()) {
            throw new IllegalArgumentException("dashboardName no valido");
        }
        if (region == null || region.length() > 32 || !REGION.matcher(region).matches()) {
            throw new IllegalArgumentException("region no valida");
        }
        if (accountId == null || !ACCOUNT_ID.matcher(accountId).matches()) {
            throw new IllegalArgumentException("accountId no valido");
        }
    }
}
