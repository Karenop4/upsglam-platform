package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.domain.exception.ConflictException;
import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ForbiddenOperationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.exception.UnauthorizedException;
import ec.edu.ups.social.domain.exception.UpstreamPersistenceException;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.ApiErrorResponse;
import java.time.Instant;
import java.util.stream.Collectors;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.bind.support.WebExchangeBindException;
import org.springframework.web.server.ServerWebExchange;
import org.springframework.web.server.ServerWebInputException;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Global Web Error Handler)
 * Responsabilidad: Traducir excepciones de dominio y validación WebFlux al
 *   esquema JSON homogéneo (ApiErrorResponse / GatewayError).
 */
@RestControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);

    @ExceptionHandler(DomainValidationException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleDomainValidation(
            DomainValidationException ex, ServerWebExchange exchange) {
        return build(HttpStatus.BAD_REQUEST, ex.getMessage(), exchange);
    }

    @ExceptionHandler(WebExchangeBindException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleValidationBind(
            WebExchangeBindException ex, ServerWebExchange exchange) {
        String message = ex.getFieldErrors().stream()
                .map(err -> err.getField() + ": " + err.getDefaultMessage())
                .collect(Collectors.joining("; "));
        if (message.isBlank()) {
            message = "Solicitud inválida";
        }
        return build(HttpStatus.BAD_REQUEST, message, exchange);
    }

    @ExceptionHandler(ServerWebInputException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleBadInput(
            ServerWebInputException ex, ServerWebExchange exchange) {
        return build(HttpStatus.BAD_REQUEST, "Parámetros o cuerpo de solicitud inválidos", exchange);
    }

    @ExceptionHandler(UnauthorizedException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleUnauthorized(
            UnauthorizedException ex, ServerWebExchange exchange) {
        return build(HttpStatus.UNAUTHORIZED, ex.getMessage(), exchange);
    }

    @ExceptionHandler(ForbiddenOperationException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleForbidden(
            ForbiddenOperationException ex, ServerWebExchange exchange) {
        return build(HttpStatus.FORBIDDEN, ex.getMessage(), exchange);
    }

    @ExceptionHandler(ResourceNotFoundException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleNotFound(
            ResourceNotFoundException ex, ServerWebExchange exchange) {
        return build(HttpStatus.NOT_FOUND, ex.getMessage(), exchange);
    }

    @ExceptionHandler(ConflictException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleConflict(
            ConflictException ex, ServerWebExchange exchange) {
        return build(HttpStatus.CONFLICT, ex.getMessage(), exchange);
    }

    @ExceptionHandler(UpstreamPersistenceException.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleUpstream(
            UpstreamPersistenceException ex, ServerWebExchange exchange) {
        log.error("Error de persistencia aguas arriba en {}: {}",
                exchange.getRequest().getPath().value(), ex.getMessage());
        return build(HttpStatus.BAD_GATEWAY, ex.getMessage(), exchange);
    }

    @ExceptionHandler(Exception.class)
    public Mono<ResponseEntity<ApiErrorResponse>> handleUnexpected(
            Exception ex, ServerWebExchange exchange) {
        log.error("Error inesperado en {}", exchange.getRequest().getPath().value(), ex);
        return build(HttpStatus.INTERNAL_SERVER_ERROR, "Error interno del servidor", exchange);
    }

    private static Mono<ResponseEntity<ApiErrorResponse>> build(
            HttpStatus status, String message, ServerWebExchange exchange) {
        ApiErrorResponse body = new ApiErrorResponse(
                Instant.now(),
                status.value(),
                status.getReasonPhrase(),
                message,
                exchange.getRequest().getPath().value()
        );
        return Mono.just(ResponseEntity.status(status).body(body));
    }
}
