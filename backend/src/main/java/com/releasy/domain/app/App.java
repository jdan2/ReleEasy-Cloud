package com.releasy.domain.app;

import java.time.Instant;
import java.util.Map;

/**
 * Aplicación de un cliente: una plantilla del catálogo configurada y vinculada a un repositorio de
 * GitHub (D-22).
 *
 * @param id         identificador interno ({@code a-xxxxxxxxxx})
 * @param tenantId   cliente propietario
 * @param name       nombre corto (slug), usado en nombres de recursos AWS
 * @param templateId plantilla del catálogo ({@code angular-static}, {@code springboot-api}...)
 * @param repository repositorio {@code owner/repo}, normalizado en minúsculas; {@code null} en las
 *                   plantillas sin código (postgresql, D-43)
 * @param branch     rama que dispara los despliegues; {@code null} si no hay repositorio
 * @param options    componentes opcionales elegidos (claves de la plantilla); serán variables de Terraform
 * @param usage      uso estimado indicado por el cliente (para la estimación de costes)
 * @param url        URL pública: provisional al crearla y real tras el primer despliegue correcto
 * @param dashboard  referencia nullable al dashboard creado con el despliegue
 */
public record App(
        String id,
        String tenantId,
        String name,
        String templateId,
        String repository,
        String branch,
        Map<String, Object> options,
        Map<String, Double> usage,
        String url,
        DashboardRef dashboard,
        Instant createdAt,
        Instant updatedAt) {

    public App {
        options = Map.copyOf(options);
        usage = Map.copyOf(usage);
    }

    public App withDeploymentResult(String newUrl, DashboardRef newDashboard, Instant now) {
        return new App(id, tenantId, name, templateId, repository, branch, options, usage,
                newUrl, newDashboard, createdAt, now);
    }

    public boolean hasRepository() {
        return repository != null;
    }

    public boolean tracksBranch(String pushedBranch) {
        return branch != null && branch.equals(pushedBranch);
    }
}
