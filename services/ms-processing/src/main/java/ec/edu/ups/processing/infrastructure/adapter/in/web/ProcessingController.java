/**
 * Capa: Infrastructure (Inbound Web Adapter)
 * Responsabilidad: Endpoints REST reactivos para envío de imagen/parámetros
 *   (POST /jobs), consulta de un job propio (GET /jobs/{id}) y listado del
 *   catálogo de los 6 filtros CUDA disponibles (GET /filters), con validación
 *   estricta de entrada. Rechazo controlado 429 cuando la cola GPU está llena.
 * Regla de Dependencia: Puede importar Spring WebFlux y el puerto de entrada
 *   ProcessImageUseCasePort. Tiene prohibido comunicarse directamente con
 *   PyCudaWebClientAdapter, SupabaseStorageAdapter o JobPostgrestAdapter.
 */
package ec.edu.ups.processing.infrastructure.adapter.in.web;

import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.FilterParameters;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.port.in.ProcessImageUseCasePort;
import ec.edu.ups.processing.infrastructure.adapter.in.web.dto.ProcessingDtos.FilterResponse;
import ec.edu.ups.processing.infrastructure.adapter.in.web.dto.ProcessingDtos.ProcessingJobResponse;
import ec.edu.ups.processing.infrastructure.config.ProcessingProperties;
import java.util.List;
import java.util.UUID;
import org.springframework.core.io.buffer.DataBufferLimitException;
import org.springframework.core.io.buffer.DataBufferUtils;
import org.springframework.http.MediaType;
import org.springframework.http.codec.multipart.FilePart;
import org.springframework.http.codec.multipart.FormFieldPart;
import org.springframework.http.codec.multipart.Part;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.Mono;

@RestController
@RequestMapping("/processing")
public class ProcessingController {

    private final ProcessImageUseCasePort processImageUseCasePort;
    private final int maxFileBytes;

    public ProcessingController(ProcessImageUseCasePort processImageUseCasePort, ProcessingProperties properties) {
        this.processImageUseCasePort = processImageUseCasePort;
        this.maxFileBytes = (int) properties.gpu().maxFileBytes();
    }

    @GetMapping("/filters")
    public Mono<List<FilterResponse>> listAvailableFilters() {
        return processImageUseCasePort.listFilters()
                .map(list -> list.stream().map(FilterResponse::from).toList());
    }

    @PostMapping(value = "/jobs", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public Mono<ProcessingJobResponse> submitProcessingJob(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            ServerWebExchange exchange) {
        return exchange.getMultipartData()
                .onErrorMap(DataBufferLimitException.class, e -> tooLarge())
                .flatMap(parts -> {
                    if (!(parts.getFirst("image") instanceof FilePart image)) {
                        return Mono.error(new ProcessingException(ProcessingErrorCode.INVALID_IMAGE,
                                "Falta el archivo 'image' en la solicitud multipart."));
                    }
                    String filterCode = field(parts, "filterCode");
                    if (filterCode == null || filterCode.isBlank()) {
                        return Mono.error(new ProcessingException(ProcessingErrorCode.UNKNOWN_FILTER,
                                "El campo 'filterCode' es obligatorio."));
                    }
                    FilterParameters params = new FilterParameters(
                            parseInt(field(parts, FilterParameters.KERNEL_SIZE)),
                            parseDouble(field(parts, FilterParameters.INTENSITY)));
                    return DataBufferUtils.join(image.content(), maxFileBytes)
                            .onErrorMap(DataBufferLimitException.class, e -> tooLarge())
                            .map(buffer -> {
                                byte[] bytes = new byte[buffer.readableByteCount()];
                                buffer.read(bytes);
                                DataBufferUtils.release(buffer);
                                return bytes;
                            })
                            .defaultIfEmpty(new byte[0])
                            .flatMap(bytes -> processImageUseCasePort.process(userId, bytes, filterCode.trim(), params));
                })
                .map(ProcessingJobResponse::from);
    }

    @GetMapping("/jobs/{jobId}")
    public Mono<ProcessingJobResponse> getProcessingJob(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID jobId) {
        return processImageUseCasePort.getJob(userId, jobId).map(ProcessingJobResponse::from);
    }

    private ProcessingException tooLarge() {
        return new ProcessingException(ProcessingErrorCode.IMAGE_TOO_LARGE_BYTES,
                "El archivo supera el máximo permitido de " + (maxFileBytes / (1024 * 1024)) + " MB.");
    }

    private static String field(MultiValueMap<String, Part> parts, String name) {
        Part part = parts.getFirst(name);
        return part instanceof FormFieldPart f ? f.value() : null;
    }

    private static Integer parseInt(String raw) {
        if (raw == null || raw.isBlank()) {
            return null;
        }
        try {
            return Integer.valueOf(raw.trim());
        } catch (NumberFormatException e) {
            throw new ProcessingException(ProcessingErrorCode.INVALID_PARAMETERS, "'kernelSize' debe ser entero.");
        }
    }

    private static Double parseDouble(String raw) {
        if (raw == null || raw.isBlank()) {
            return null;
        }
        try {
            return Double.valueOf(raw.trim());
        } catch (NumberFormatException e) {
            throw new ProcessingException(ProcessingErrorCode.INVALID_PARAMETERS, "'intensity' debe ser numérico.");
        }
    }
}
