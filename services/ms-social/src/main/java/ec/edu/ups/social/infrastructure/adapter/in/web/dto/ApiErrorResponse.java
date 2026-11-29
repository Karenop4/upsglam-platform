package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import java.time.Instant;

/**
 * Formato homogéneo de error alineado con GatewayError en docs/architecture/openapi.yaml.
 */
public record ApiErrorResponse(
        Instant timestamp,
        int status,
        String error,
        String message,
        String path
) {
}
