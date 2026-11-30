/**
 * Capa: Infrastructure (Inbound Error Mapping)
 * Responsabilidad: Traducir ProcessingException (código de dominio) a HTTP y al
 *   esquema ProcessingError del contrato. 429 incluye Retry-After. Nunca expone
 *   trazas internas al cliente.
 * Regla de Dependencia: Spring WebFlux.
 */
package ec.edu.ups.processing.infrastructure.adapter.in.web;

import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.infrastructure.adapter.in.web.dto.ProcessingDtos.ProcessingErrorResponse;
import java.time.Instant;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.server.ServerWebInputException;
import org.springframework.web.server.UnsupportedMediaTypeStatusException;

@RestControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);
    static final String RETRY_AFTER_SECONDS = "2";

    static HttpStatus statusOf(ProcessingErrorCode code) {
        return switch (code) {
            case INVALID_IMAGE, IMAGE_TOO_LARGE_DIMENSIONS, UNKNOWN_FILTER, INVALID_PARAMETERS -> HttpStatus.BAD_REQUEST;
            case IMAGE_TOO_LARGE_BYTES -> HttpStatus.PAYLOAD_TOO_LARGE;
            case JOB_NOT_FOUND -> HttpStatus.NOT_FOUND;
            case GPU_QUEUE_FULL -> HttpStatus.TOO_MANY_REQUESTS;
            case GPU_UNAVAILABLE, GPU_QUEUE_TIMEOUT -> HttpStatus.SERVICE_UNAVAILABLE;
            case GPU_TIMEOUT -> HttpStatus.GATEWAY_TIMEOUT;
            case GPU_PROCESSING_FAILED, STORAGE_ERROR, PERSISTENCE_ERROR, RESULT_NOT_FOUND -> HttpStatus.BAD_GATEWAY;
            case INTERRUPTED -> HttpStatus.INTERNAL_SERVER_ERROR;
        };
    }

    @ExceptionHandler(ProcessingException.class)
    public ResponseEntity<ProcessingErrorResponse> handleProcessing(ProcessingException ex) {
        HttpStatus status = statusOf(ex.code());
        ResponseEntity.BodyBuilder builder = ResponseEntity.status(status);
        if (status == HttpStatus.TOO_MANY_REQUESTS) {
            builder.header("Retry-After", RETRY_AFTER_SECONDS);
        }
        return builder.body(body(ex.jobId(), ex.code(), ex.getMessage(), ex.metrics() != null));
    }

    @ExceptionHandler({ServerWebInputException.class, UnsupportedMediaTypeStatusException.class})
    public ResponseEntity<ProcessingErrorResponse> handleBadInput(Exception ex) {
        return ResponseEntity.badRequest().body(body(null, ProcessingErrorCode.INVALID_PARAMETERS,
                "Solicitud inválida: revise el formato multipart, los parámetros y los identificadores.", false));
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ProcessingErrorResponse> handleUnexpected(Exception ex) {
        log.error("UNEXPECTED_ERROR", ex);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(body(null,
                ProcessingErrorCode.GPU_PROCESSING_FAILED, "Error interno de ms-processing.", false));
    }

    private static ProcessingErrorResponse body(java.util.UUID jobId, ProcessingErrorCode code, String message, boolean metrics) {
        return new ProcessingErrorResponse(jobId, "FAILED", code.name(), message, metrics, Instant.now());
    }
}
