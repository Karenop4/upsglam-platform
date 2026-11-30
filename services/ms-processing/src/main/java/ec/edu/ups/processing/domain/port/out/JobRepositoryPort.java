/**
 * Capa: Domain (Outbound Port)
 * Responsabilidad: Persistencia de processing_requests y gpu_metrics.
 *   Escrituras: solo el backend (service_role). Lecturas: con el JWT del
 *   usuario (RLS por dueño) además del filtro explícito por user_id.
 * Regla de Dependencia: Solo tipos del dominio y Reactor.
 */
package ec.edu.ups.processing.domain.port.out;

import ec.edu.ups.processing.domain.model.GpuMetrics;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.model.ProcessingJob;
import ec.edu.ups.processing.domain.model.ProcessingStatus;
import java.time.Instant;
import java.util.Map;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

public interface JobRepositoryPort {

    Mono<Void> create(ProcessingJob job);

    Mono<Void> markProcessing(UUID jobId);

    Mono<Void> markCompleted(UUID jobId, Map<String, Number> effectiveParameters, String processedUrl, Instant completedAt);

    Mono<Void> saveMetrics(UUID jobId, GpuMetrics metrics);

    Mono<Void> markFailed(UUID jobId, ProcessingErrorCode code, String message, Instant at);

    Mono<ProcessingJob> findForUser(UUID userId, UUID jobId);

    Flux<ProcessingJob> history(UUID userId, int limit, int offset, ProcessingStatus status);

    /** Marca como FAILED (INTERRUPTED) los jobs QUEUED/PROCESSING huérfanos. Devuelve cuántos. */
    Mono<Long> failOrphans(Instant at);
}
