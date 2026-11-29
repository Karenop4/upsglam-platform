package ec.edu.ups.social.infrastructure.adapter.out.persistence;

import ec.edu.ups.social.domain.exception.ConflictException;
import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ForbiddenOperationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.exception.UnauthorizedException;
import ec.edu.ups.social.domain.exception.UpstreamPersistenceException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.reactive.function.client.WebClientRequestException;
import org.springframework.web.reactive.function.client.WebClientResponseException;

/**
 * Capa: Infrastructure (Outbound Persistence Error Translator)
 * Responsabilidad: Traducir errores HTTP y códigos PostgreSQL de PostgREST a
 *   excepciones de dominio limpias sin filtrar detalles internos al cliente.
 */
final class PostgrestErrorMapper {

    private static final Logger log = LoggerFactory.getLogger(PostgrestErrorMapper.class);

    private PostgrestErrorMapper() {
    }

    static Throwable map(Throwable throwable, String operation) {
        if (throwable instanceof WebClientResponseException ex) {
            int status = ex.getStatusCode().value();
            String body = ex.getResponseBodyAsString();
            log.warn("PostgREST error en {} (HTTP {}): {}", operation, status, body);

            if (status == 401) {
                return new UnauthorizedException("Token rechazado por el servicio de datos");
            }
            if (status == 403 || body.contains("42501")) {
                return new ForbiddenOperationException("Operación no permitida por políticas de acceso");
            }
            if (status == 409 || body.contains("23505")) {
                return new ConflictException("El registro ya existe o entra en conflicto con uno existente");
            }
            if (status == 404 || body.contains("23503")) {
                return new ResourceNotFoundException("El recurso referenciado no existe");
            }
            if (status == 400 || body.contains("22P02") || body.contains("23514")) {
                return new DomainValidationException("Datos inválidos para la operación solicitada");
            }
            return new UpstreamPersistenceException("Error en el servicio de persistencia (" + status + ")", ex);
        }

        if (throwable instanceof WebClientRequestException ex) {
            log.error("Fallo de red hacia PostgREST en {}: {}", operation, ex.getMessage());
            return new UpstreamPersistenceException("No se pudo comunicar con Supabase PostgREST", ex);
        }

        return throwable;
    }
}
