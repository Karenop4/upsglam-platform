/**
 * Capa: Infrastructure (Configuration)
 * Responsabilidad: Propiedades tipadas y validadas de ms-processing
 *   (prefijo `upsglam`, ver application.properties y docker-compose.yml).
 * Regla de Dependencia: Spring Boot ConfigurationProperties.
 */
package ec.edu.ups.processing.infrastructure.config;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.validation.annotation.Validated;

@Validated
@ConfigurationProperties(prefix = "upsglam")
public record ProcessingProperties(@Valid @NotNull Supabase supabase, @Valid @NotNull Gpu gpu) {

    public record Supabase(
            @NotBlank String restUrl,
            @NotBlank String storageUrl,
            @NotBlank String publicBucket,
            @NotBlank String privateBucket,
            @NotBlank String anonKey,
            @NotBlank String serviceRoleKey,
            @Positive int signedUrlTtlSeconds,
            @Positive int connectTimeoutMs,
            @NotNull Duration responseTimeout
    ) {
    }

    public record Gpu(
            @NotBlank String baseUrl,
            @Positive int connectTimeoutMs,
            @NotNull Duration responseTimeout,
            @Positive int maxFileSizeMb,
            @NotNull Duration catalogTtl
    ) {
        public long maxFileBytes() {
            return (long) maxFileSizeMb * 1024 * 1024;
        }
    }
}
