/**
 * Capa: Domain (Inbound Port)
 * Responsabilidad: Casos de uso expuestos a los controladores: procesar una
 *   imagen, consultar un job propio, historial y catálogo de filtros.
 * Regla de Dependencia: Solo tipos del dominio y Reactor (Mono/Flux).
 */
package ec.edu.ups.processing.domain.port.in;

import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.FilterParameters;
import ec.edu.ups.processing.domain.model.ProcessingJob;
import ec.edu.ups.processing.domain.model.ProcessingStatus;
import java.util.List;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

public interface ProcessImageUseCasePort {

    /** Procesa la imagen de forma síncrona: completa = COMPLETED con métricas reales. */
    Mono<ProcessingJob> process(UUID userId, byte[] imageBytes, String filterCode, FilterParameters parameters);

    Mono<ProcessingJob> getJob(UUID userId, UUID jobId);

    Flux<ProcessingJob> history(UUID userId, int limit, int offset, ProcessingStatus status);

    Mono<List<FilterDescriptor>> listFilters();
}
