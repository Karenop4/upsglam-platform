/**
 * Capa: Domain (Outbound Port)
 * Responsabilidad: Contrato con ms-gpu-pycuda (POST /internal/gpu/process,
 *   GET/DELETE /internal/gpu/results/{id}, GET /internal/gpu/filters).
 *   Los fallos se emiten como ProcessingException con el código que reporta la GPU.
 * Regla de Dependencia: Solo tipos del dominio y Reactor.
 */
package ec.edu.ups.processing.domain.port.out;

import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.FilterParameters;
import ec.edu.ups.processing.domain.model.GpuMetrics;
import ec.edu.ups.processing.domain.model.ImageUpload;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import reactor.core.publisher.Mono;

public interface GpuServiceClientPort {

    Mono<GpuResult> process(UUID jobId, UUID userId, ImageUpload image, String filterCode, FilterParameters parameters);

    Mono<byte[]> downloadResult(UUID jobId);

    Mono<Void> deleteResult(UUID jobId);

    Mono<List<FilterDescriptor>> listFilters();

    record GpuResult(Map<String, Number> effectiveParameters, GpuMetrics metrics, int width, int height) {
    }
}
