package ec.edu.ups.social.domain.exception;

/**
 * Excepciones de dominio puras (sin dependencias HTTP/Spring).
 */
public class DomainValidationException extends RuntimeException {
    public DomainValidationException(String message) {
        super(message);
    }
}
