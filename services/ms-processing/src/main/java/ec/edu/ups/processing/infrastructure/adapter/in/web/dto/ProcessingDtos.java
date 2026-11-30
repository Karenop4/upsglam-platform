/**
 * Capa: Infrastructure (Inbound DTOs)
 * Responsabilidad: Respuestas JSON de /processing/* según docs/architecture/openapi.yaml
 *   (ProcessingJob, ProcessingError, FilterDescriptor).
 * Regla de Dependencia: Solo anotaciones Jackson y modelo de dominio.
 */
package ec.edu.ups.processing.infrastructure.adapter.in.web.dto;

import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.GpuMetrics;
import ec.edu.ups.processing.domain.model.ProcessingJob;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;

public final class ProcessingDtos {

    private ProcessingDtos() {
    }

    public record ProcessingJobResponse(
            UUID id,
            UUID userId,
            String filterCode,
            Map<String, Number> parameters,
            String status,
            String originalImageUrl,
            Instant originalUrlExpiresAt,
            String processedImageUrl,
            String errorCode,
            String errorMessage,
            GpuMetrics gpuMetrics,
            Double totalTimeMs,
            Instant createdAt,
            Instant completedAt
    ) {
        public static ProcessingJobResponse from(ProcessingJob j) {
            return new ProcessingJobResponse(j.id(), j.userId(), j.filterType().name(), j.parameters(), j.status().name(),
                    j.originalImageUrl(), j.originalUrlExpiresAt(), j.processedImageUrl(),
                    j.errorCode() == null ? null : j.errorCode().name(), j.errorMessage(), j.gpuMetrics(),
                    j.totalTimeMs() == null ? null : Math.round(j.totalTimeMs() * 10) / 10.0, j.createdAt(), j.completedAt());
        }
    }

    public record ProcessingErrorResponse(
            UUID jobId,
            String status,
            String errorCode,
            String message,
            boolean metricsAvailable,
            Instant timestamp
    ) {
    }

    public record FilterParameterResponse(
            String name,
            String type,
            @JsonProperty("default") Double defaultValue,
            Double min,
            Double max,
            List<Double> allowedValues,
            String description
    ) {
    }

    public record FilterResponse(String code, String displayName, String description, String kind,
                                 List<FilterParameterResponse> parameters) {
        public static FilterResponse from(FilterDescriptor d) {
            return new FilterResponse(d.code(), d.displayName(), d.description(), d.kind(), d.parameters().stream()
                    .map(p -> new FilterParameterResponse(p.name(), p.type(), p.defaultValue(), p.min(), p.max(),
                            p.allowedValues(), p.description()))
                    .toList());
        }
    }
}
