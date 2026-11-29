package ec.edu.ups.social.domain.exception;

public class UpstreamPersistenceException extends RuntimeException {
    public UpstreamPersistenceException(String message, Throwable cause) {
        super(message, cause);
    }

    public UpstreamPersistenceException(String message) {
        super(message);
    }
}
