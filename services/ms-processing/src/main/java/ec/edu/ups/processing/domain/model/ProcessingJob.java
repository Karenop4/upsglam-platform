/**
 * Capa: Domain (Model)
 * Responsabilidad: Solicitud de procesamiento (fila de processing_requests +
 *   gpu_metrics). `originalImagePath` es la ruta del objeto en el bucket privado;
 *   `originalImageUrl` es una URL firmada temporal que se genera en cada
 *   lectura y nunca se persiste.
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

import java.time.Instant;
import java.util.Map;
import java.util.UUID;

public record ProcessingJob(
        UUID id,
        UUID userId,
        FilterType filterType,
        Map<String, Number> parameters,
        ProcessingStatus status,
        String originalImagePath,
        String originalImageUrl,
        Instant originalUrlExpiresAt,
        String processedImageUrl,
        ProcessingErrorCode errorCode,
        String errorMessage,
        GpuMetrics gpuMetrics,
        Double totalTimeMs,
        Instant createdAt,
        Instant completedAt
) {

    public static ProcessingJob newJob(UUID id, UUID userId, FilterType filterType,
                                       Map<String, Number> parameters, String originalImagePath) {
        return new ProcessingJob(id, userId, filterType, parameters, ProcessingStatus.QUEUED,
                originalImagePath, null, null, null, null, null, null, null, Instant.now(), null);
    }

    public ProcessingJob completed(Map<String, Number> effectiveParameters, String processedUrl,
                                   GpuMetrics metrics, Instant at) {
        return new ProcessingJob(id, userId, filterType, effectiveParameters, ProcessingStatus.COMPLETED,
                originalImagePath, originalImageUrl, originalUrlExpiresAt, processedUrl, null, null,
                metrics, totalTimeMs, createdAt, at);
    }

    public ProcessingJob withSignedOriginal(String url, Instant expiresAt) {
        return new ProcessingJob(id, userId, filterType, parameters, status, originalImagePath, url, expiresAt,
                processedImageUrl, errorCode, errorMessage, gpuMetrics, totalTimeMs, createdAt, completedAt);
    }

    public ProcessingJob withTotalTimeMs(double ms) {
        return new ProcessingJob(id, userId, filterType, parameters, status, originalImagePath, originalImageUrl,
                originalUrlExpiresAt, processedImageUrl, errorCode, errorMessage, gpuMetrics, ms, createdAt,
                completedAt);
    }
}
