/**
 * Capa: Domain (Exception)
 * Responsabilidad: Error de procesamiento con código estable. `jobId` es null si
 *   el rechazo ocurrió antes de crear la solicitud; `metrics` solo existe si el
 *   servicio GPU reportó mediciones reales antes de fallar.
 * Regla de Dependencia: Java puro; el adaptador web decide el código HTTP.
 */
package ec.edu.ups.processing.domain.exception;

import ec.edu.ups.processing.domain.model.GpuMetrics;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import java.util.UUID;

public class ProcessingException extends RuntimeException {

    private final ProcessingErrorCode code;
    private final UUID jobId;
    private final GpuMetrics metrics;

    public ProcessingException(ProcessingErrorCode code, String message) {
        this(code, message, null, null, null);
    }

    public ProcessingException(ProcessingErrorCode code, String message, UUID jobId, GpuMetrics metrics, Throwable cause) {
        super(message, cause);
        this.code = code;
        this.jobId = jobId;
        this.metrics = metrics;
    }

    public ProcessingErrorCode code() {
        return code;
    }

    public UUID jobId() {
        return jobId;
    }

    public GpuMetrics metrics() {
        return metrics;
    }

    public ProcessingException withJobId(UUID id) {
        return new ProcessingException(code, getMessage(), id, metrics, getCause());
    }
}
