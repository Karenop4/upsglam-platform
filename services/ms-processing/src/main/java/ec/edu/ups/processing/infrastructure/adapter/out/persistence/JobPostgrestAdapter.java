/**
 * Capa: Infrastructure (Outbound Persistence Adapter)
 * Responsabilidad: Persistencia reactiva de processing_requests y gpu_metrics
 *   vía Supabase PostgREST (HTTP no bloqueante, sin driver JDBC).
 *   - Escrituras con service_role: los usuarios no pueden crear ni modificar
 *     solicitudes (políticas RLS de las migraciones 002/003).
 *   - Lecturas con el JWT del usuario (Reactor Context) + filtro user_id: la RLS
 *     garantiza que solo vea su propio historial.
 * Regla de Dependencia: Implementa JobRepositoryPort con WebClient.
 */
package ec.edu.ups.processing.infrastructure.adapter.out.persistence;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.Dim3;
import ec.edu.ups.processing.domain.model.FilterType;
import ec.edu.ups.processing.domain.model.GpuMetrics;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.model.ProcessingJob;
import ec.edu.ups.processing.domain.model.ProcessingStatus;
import ec.edu.ups.processing.infrastructure.config.WebClientConfig;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Component;
import org.springframework.web.reactive.function.client.WebClient;
import org.springframework.web.util.UriBuilder;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

@Component
public class JobPostgrestAdapter implements ec.edu.ups.processing.domain.port.out.JobRepositoryPort {

    private static final String TABLE = "/processing_requests";
    private static final String SELECT = "*,gpu_metrics(*)";

    private final WebClient service;
    private final WebClient user;

    public JobPostgrestAdapter(@Qualifier(WebClientConfig.SUPABASE_SERVICE) WebClient service,
                               @Qualifier(WebClientConfig.SUPABASE_USER) WebClient user) {
        this.service = service;
        this.user = user;
    }

    // ------------------------------------------------------------ escrituras
    @Override
    public Mono<Void> create(ProcessingJob job) {
        Map<String, Object> row = new HashMap<>();
        row.put("id", job.id());
        row.put("user_id", job.userId());
        row.put("filter_code", job.filterType().name());
        row.put("status", ProcessingStatus.QUEUED.name());
        row.put("original_image_url", job.originalImagePath());
        row.put("parameters", job.parameters());
        return write(service.post().uri(TABLE).header("Prefer", "return=minimal").bodyValue(row));
    }

    @Override
    public Mono<Void> markProcessing(UUID jobId) {
        return patch(jobId, Map.of("status", ProcessingStatus.PROCESSING.name()), false);
    }

    @Override
    public Mono<Void> markCompleted(UUID jobId, Map<String, Number> effectiveParameters, String processedUrl, Instant completedAt) {
        Map<String, Object> body = new HashMap<>();
        body.put("status", ProcessingStatus.COMPLETED.name());
        body.put("processed_image_url", processedUrl);
        body.put("parameters", effectiveParameters);
        body.put("completed_at", completedAt.toString());
        body.put("error_code", null);
        body.put("error_message", null);
        return patch(jobId, body, false);
    }

    @Override
    public Mono<Void> saveMetrics(UUID jobId, GpuMetrics m) {
        Map<String, Object> row = new HashMap<>();
        row.put("processing_request_id", jobId);
        row.put("image_width", m.imageWidth());
        row.put("image_height", m.imageHeight());
        row.put("block_dim", m.blockDim().toDbString());
        row.put("grid_dim", m.gridDim().toDbString());
        row.put("total_threads", m.totalThreads());
        row.put("kernel_time_ms", m.kernelTimeMs());
        row.put("transfer_time_ms", m.transferTimeMs());
        row.put("queue_wait_ms", m.queueWaitMs());
        row.put("device_name", m.deviceName());
        return write(service.post().uri("/gpu_metrics")
                .header("Prefer", "return=minimal,resolution=merge-duplicates")
                .bodyValue(row));
    }

    @Override
    public Mono<Void> markFailed(UUID jobId, ProcessingErrorCode code, String message, Instant at) {
        Map<String, Object> body = new HashMap<>();
        body.put("status", ProcessingStatus.FAILED.name());
        body.put("error_code", code.name());
        body.put("error_message", message == null ? null : message.substring(0, Math.min(message.length(), 500)));
        body.put("completed_at", at.toString());
        return patch(jobId, body, true);
    }

    @Override
    public Mono<Long> failOrphans(Instant at) {
        Map<String, Object> body = Map.of(
                "status", ProcessingStatus.FAILED.name(),
                "error_code", ProcessingErrorCode.INTERRUPTED.name(),
                "error_message", "Solicitud interrumpida por reinicio de ms-processing.",
                "completed_at", at.toString());
        return service.patch()
                .uri(b -> b.path(TABLE).queryParam("status", "in.(QUEUED,PROCESSING)").queryParam("select", "id").build())
                .header("Prefer", "return=representation")
                .bodyValue(body)
                .retrieve()
                .bodyToFlux(IdRow.class)
                .count()
                .onErrorMap(JobPostgrestAdapter::persistenceError);
    }

    // -------------------------------------------------------------- lecturas
    @Override
    public Mono<ProcessingJob> findForUser(UUID userId, UUID jobId) {
        return user.get()
                .uri(b -> b.path(TABLE).queryParam("id", "eq." + jobId).queryParam("user_id", "eq." + userId)
                        .queryParam("select", SELECT).build())
                .retrieve()
                .bodyToFlux(RequestRow.class)
                .next()
                .map(RequestRow::toDomain)
                .onErrorMap(JobPostgrestAdapter::persistenceError);
    }

    @Override
    public Flux<ProcessingJob> history(UUID userId, int limit, int offset, ProcessingStatus status) {
        return user.get()
                .uri(b -> {
                    UriBuilder ub = b.path(TABLE).queryParam("user_id", "eq." + userId).queryParam("select", SELECT)
                            .queryParam("order", "created_at.desc").queryParam("limit", limit).queryParam("offset", offset);
                    if (status != null) {
                        ub.queryParam("status", "eq." + status.name());
                    }
                    return ub.build();
                })
                .retrieve()
                .bodyToFlux(RequestRow.class)
                .map(RequestRow::toDomain)
                .onErrorMap(JobPostgrestAdapter::persistenceError);
    }

    // --------------------------------------------------------------- interno
    private Mono<Void> patch(UUID jobId, Map<String, Object> body, boolean onlyIfNotCompleted) {
        return write(service.patch()
                .uri(b -> {
                    UriBuilder ub = b.path(TABLE).queryParam("id", "eq." + jobId);
                    if (onlyIfNotCompleted) {
                        ub.queryParam("status", "neq." + ProcessingStatus.COMPLETED.name());
                    }
                    return ub.build();
                })
                .header("Prefer", "return=minimal")
                .bodyValue(body));
    }

    private static Mono<Void> write(WebClient.RequestHeadersSpec<?> spec) {
        return spec.retrieve().toBodilessEntity().then().onErrorMap(JobPostgrestAdapter::persistenceError);
    }

    private static Throwable persistenceError(Throwable e) {
        return e instanceof ProcessingException ? e : new ProcessingException(ProcessingErrorCode.PERSISTENCE_ERROR,
                "No se pudo acceder al historial de procesamiento en Supabase.", null, null, e);
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record IdRow(UUID id) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record RequestRow(
            UUID id,
            @JsonProperty("user_id") UUID userId,
            @JsonProperty("filter_code") String filterCode,
            String status,
            @JsonProperty("original_image_url") String originalImagePath,
            @JsonProperty("processed_image_url") String processedImageUrl,
            @JsonProperty("error_code") String errorCode,
            @JsonProperty("error_message") String errorMessage,
            Map<String, Object> parameters,
            @JsonProperty("created_at") OffsetDateTime createdAt,
            @JsonProperty("completed_at") OffsetDateTime completedAt,
            @JsonProperty("gpu_metrics") Object gpuMetrics
    ) {
        ProcessingJob toDomain() {
            Map<String, Number> params = new LinkedHashMap<>();
            if (parameters != null) {
                parameters.forEach((k, v) -> {
                    if (v instanceof Number n) {
                        params.put(k, n);
                    }
                });
            }
            ProcessingErrorCode code = null;
            if (errorCode != null) {
                try {
                    code = ProcessingErrorCode.valueOf(errorCode);
                } catch (IllegalArgumentException ignored) {
                    code = ProcessingErrorCode.GPU_PROCESSING_FAILED;
                }
            }
            return new ProcessingJob(id, userId, FilterType.valueOf(filterCode), params, ProcessingStatus.valueOf(status),
                    originalImagePath, null, null, processedImageUrl, code, errorMessage, metrics(gpuMetrics), null,
                    createdAt == null ? null : createdAt.toInstant(), completedAt == null ? null : completedAt.toInstant());
        }

        /** PostgREST embebe gpu_metrics como objeto (relación 1:1) o como lista según la versión. */
        private static GpuMetrics metrics(Object raw) {
            Object value = raw instanceof List<?> list ? (list.isEmpty() ? null : list.get(0)) : raw;
            if (!(value instanceof Map<?, ?> m) || m.get("kernel_time_ms") == null) {
                return null;
            }
            return new GpuMetrics(
                    num(m.get("image_width")).intValue(),
                    num(m.get("image_height")).intValue(),
                    Dim3.parse((String) m.get("block_dim")),
                    Dim3.parse((String) m.get("grid_dim")),
                    num(m.get("total_threads")).longValue(),
                    num(m.get("kernel_time_ms")).doubleValue(),
                    m.get("transfer_time_ms") == null ? null : num(m.get("transfer_time_ms")).doubleValue(),
                    m.get("queue_wait_ms") == null ? null : num(m.get("queue_wait_ms")).doubleValue(),
                    (String) m.get("device_name"));
        }

        private static Number num(Object o) {
            return o instanceof Number n ? n : Double.valueOf(String.valueOf(o));
        }
    }
}
