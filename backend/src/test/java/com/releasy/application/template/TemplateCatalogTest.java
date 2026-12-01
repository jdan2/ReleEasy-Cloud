package com.releasy.application.template;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;

import java.io.InputStream;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Comprueba que el catálogo exportado del portal se carga y que la validación da los mismos resultados
 * que {@code validateOptions} del portal (ver {@code template-catalog.spec.ts}).
 */
class TemplateCatalogTest {

    private final TemplateCatalog catalog = load();
    private final JsonNode angular = catalog.find("angular-static").orElseThrow();
    private final JsonNode spring = catalog.find("springboot-api").orElseThrow();

    private static TemplateCatalog load() {
        try (InputStream json = TemplateCatalogTest.class.getResourceAsStream("/catalog/templates.json")) {
            return TemplateCatalog.load(json, new ObjectMapper());
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    @Test
    void contieneLasCuatroPlantillas() {
        assertThat(catalog.all()).extracting(t -> t.path("id").asText())
                .containsExactly("angular-static", "springboot-api", "angular-springboot", "postgresql");
    }

    @Test
    void soloLasPlantillasQueCompilanCodigoNecesitanRepositorio() {
        assertThat(catalog.all()).filteredOn(t -> !TemplateCatalog.needsRepository(t))
                .extracting(t -> t.path("id").asText())
                .containsExactly("postgresql");
    }

    @Test
    void lasOpcionesPorDefectoSonValidasConEmailDeAvisosYIpAutorizada() {
        for (JsonNode template : catalog.all()) {
            Map<String, Object> options = defaults(template);
            options.put("notification_email", "ops@acme.es");
            if (template.path("id").asText().equals("postgresql")) {
                assertThat(catalog.validateOptions(template, options))
                        .containsExactly("IP o rango autorizado: es obligatorio.");
                options.put("db_allowed_cidr", "203.0.113.10/32");
            }
            assertThat(catalog.validateOptions(template, options)).as(template.path("id").asText()).isEmpty();
        }
    }

    @Test
    void laIpAutorizadaDePostgresqlEsUnaIpv4ConPrefijoDe8A32() {
        JsonNode postgres = catalog.find("postgresql").orElseThrow();
        Map<String, Object> options = defaults(postgres);
        options.put("db_alarms", false);
        for (String bad : List.of("0.0.0.0/0", "10.0.0.0/7", "203.0.113.10", "300.1.1.1/32")) {
            options.put("db_allowed_cidr", bad);
            assertThat(catalog.validateOptions(postgres, options)).as(bad).singleElement().asString().contains("IPv4");
        }
        options.put("db_allowed_cidr", "203.0.113.0/24");
        assertThat(catalog.validateOptions(postgres, options)).isEmpty();
    }

    @Test
    void exigeEmailSiHayAlarmasYDominioSoloSiSeActiva() {
        Map<String, Object> options = defaults(angular);
        assertThat(catalog.validateOptions(angular, options)).containsExactly(
                "Email para alarmas: es obligatorio si activas alguna alarma.");

        options.put("front_alarms", false);
        options.put("custom_domain", true);
        options.put("domain_name", "No Valido");
        assertThat(catalog.validateOptions(angular, options)).containsExactly(
                "Nombre de dominio: Introduce un dominio válido en minúsculas (p. ej. www.mitienda.es).",
                "Certificado de ACM (ARN): es obligatorio.");

        // El certificado debe ser de us-east-1, la región de la que CloudFront los toma (D-44).
        options.put("domain_name", "www.acme.es");
        options.put("acm_certificate_arn", "arn:aws:acm:eu-west-1:123456789012:certificate/0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b");
        assertThat(catalog.validateOptions(angular, options)).singleElement().asString().contains("us-east-1");
        options.put("acm_certificate_arn", "arn:aws:acm:us-east-1:123456789012:certificate/0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b");
        assertThat(catalog.validateOptions(angular, options)).isEmpty();
    }

    @Test
    void validaRangosMinimoMaximoYVariables() {
        Map<String, Object> options = defaults(spring);
        options.put("backend_alarms", false);
        options.put("min_instances", 0);
        options.put("env_vars", Map.of("mal-nombre", "x", "RELEASY_TOKEN", "y"));

        List<String> errors = catalog.validateOptions(spring, options);

        assertThat(errors).contains("Instancias mínimas: debe estar entre 1 y 10.");
        assertThat(errors).anyMatch(e -> e.contains("mal-nombre"));
        assertThat(errors).anyMatch(e -> e.contains("reservado"));

        options.put("min_instances", 3);
        options.put("max_instances", 2);
        options.put("env_vars", Map.of());
        assertThat(catalog.validateOptions(spring, options))
                .containsExactly("Instancias máximas: no puede ser menor que el mínimo.");
    }

    @Test
    void descartaOpcionesYUsosQueLaPlantillaNoDeclara() {
        Map<String, Object> options = defaults(spring);
        options.put("sqs_queue", true);

        assertThat(catalog.knownOptions(spring, options)).doesNotContainKey("sqs_queue").containsKey("instance_type");
        assertThat(catalog.knownUsage(spring, Map.of("apiRequestsPerMonth", 1000, "pageViewsPerMonth", 5, "responseSizeKb", -1)))
                .containsOnlyKeys("apiRequestsPerMonth");
    }

    @Test
    void validaLaBaseDeDatosSoloSiEstaActivadaYRechazaValoresFueraDelCatalogo() {
        Map<String, Object> options = defaults(spring);
        options.put("backend_alarms", false);
        options.put("db_storage_gb", 5);
        options.put("db_instance_class", "db.r6g.16xlarge");
        // Con la base de datos desactivada, sus campos están ocultos y no se validan.
        assertThat(catalog.validateOptions(spring, options)).isEmpty();

        options.put("database", true);
        assertThat(catalog.validateOptions(spring, options)).containsExactlyInAnyOrder(
                "Tamaño de la base de datos: elige una de las opciones disponibles.",
                "Almacenamiento: debe estar entre 20 y 1000.");
    }

    @Test
    void rechazaUnTipoDeInstanciaQueNoEstaEnElCatalogo() {
        Map<String, Object> options = defaults(spring);
        options.put("backend_alarms", false);
        options.put("instance_type", "p5.48xlarge");

        assertThat(catalog.validateOptions(spring, options))
                .containsExactly("Tipo de instancia: elige una de las opciones disponibles.");
    }

    /** Equivalente a {@code defaultOptions} del portal. */
    private static Map<String, Object> defaults(JsonNode template) {
        Map<String, Object> options = new HashMap<>();
        for (JsonNode field : TemplateCatalog.fields(template)) {
            JsonNode value = field.get("default");
            options.put(field.path("key").asText(), new ObjectMapper().convertValue(value, Object.class));
        }
        return options;
    }
}
