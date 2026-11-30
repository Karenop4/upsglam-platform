/**
 * Capa: Infrastructure (Inbound Web Adapter)
 * Responsabilidad: GET /processing/history del usuario autenticado (orden
 *   cronológico descendente, paginado, filtro opcional por estado), incluyendo
 *   imágenes original (URL firmada) y resultado, filtro, parámetros, estado y
 *   métricas GPU.
 * Regla de Dependencia: Spring WebFlux + puerto de entrada.
 */
package ec.edu.ups.processing.infrastructure.adapter.in.web;

import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.model.ProcessingStatus;
import ec.edu.ups.processing.domain.port.in.ProcessImageUseCasePort;
import ec.edu.ups.processing.infrastructure.adapter.in.web.dto.ProcessingDtos.ProcessingJobResponse;
import java.util.List;
import java.util.UUID;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Mono;

@RestController
@RequestMapping("/processing/history")
public class HistoryController {

    private final ProcessImageUseCasePort processImageUseCasePort;

    public HistoryController(ProcessImageUseCasePort processImageUseCasePort) {
        this.processImageUseCasePort = processImageUseCasePort;
    }

    @GetMapping
    public Mono<List<ProcessingJobResponse>> getUserProcessingHistory(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @RequestParam(defaultValue = "20") int limit,
            @RequestParam(defaultValue = "0") int offset,
            @RequestParam(required = false) String status) {
        if (limit < 1 || limit > 50 || offset < 0) {
            return Mono.error(new ProcessingException(ProcessingErrorCode.INVALID_PARAMETERS,
                    "limit debe estar entre 1 y 50 y offset debe ser >= 0."));
        }
        ProcessingStatus parsed;
        try {
            parsed = status == null || status.isBlank() ? null : ProcessingStatus.valueOf(status.trim().toUpperCase());
        } catch (IllegalArgumentException e) {
            return Mono.error(new ProcessingException(ProcessingErrorCode.INVALID_PARAMETERS,
                    "status debe ser QUEUED, PROCESSING, COMPLETED o FAILED."));
        }
        return processImageUseCasePort.history(userId, limit, offset, parsed)
                .map(ProcessingJobResponse::from)
                .collectList();
    }
}
