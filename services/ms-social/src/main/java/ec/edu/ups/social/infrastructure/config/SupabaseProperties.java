package ec.edu.ups.social.infrastructure.config;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.validation.annotation.Validated;

/**
 * Capa: Infrastructure (Externalized Configuration)
 * Responsabilidad: Propiedades tipadas y validadas para el cliente PostgREST de Supabase.
 */
@Validated
@ConfigurationProperties(prefix = "upsglam.supabase")
public record SupabaseProperties(
        @NotBlank String restUrl,
        @NotBlank String anonKey,
        @Positive int connectTimeoutMs,
        @NotNull Duration responseTimeout
) {
}
