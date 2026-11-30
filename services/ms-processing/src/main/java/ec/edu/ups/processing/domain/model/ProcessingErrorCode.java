/**
 * Capa: Domain (Model)
 * Responsabilidad: Códigos de error estables del procesamiento (ProcessingErrorCode
 *   en docs/architecture/openapi.yaml). Se persisten en processing_requests.error_code
 *   y se devuelven al cliente; el adaptador web los traduce a HTTP.
 * Regla de Dependencia: Java puro, sin dependencias de frameworks.
 */
package ec.edu.ups.processing.domain.model;

public enum ProcessingErrorCode {
    INVALID_IMAGE,
    IMAGE_TOO_LARGE_BYTES,
    IMAGE_TOO_LARGE_DIMENSIONS,
    UNKNOWN_FILTER,
    INVALID_PARAMETERS,
    GPU_QUEUE_FULL,
    GPU_QUEUE_TIMEOUT,
    GPU_UNAVAILABLE,
    GPU_PROCESSING_FAILED,
    GPU_TIMEOUT,
    STORAGE_ERROR,
    PERSISTENCE_ERROR,
    JOB_NOT_FOUND,
    RESULT_NOT_FOUND,
    INTERRUPTED;

    /** Convierte el código que devuelve ms-gpu-pycuda; desconocido -> GPU_PROCESSING_FAILED. */
    public static ProcessingErrorCode fromGpu(String code) {
        if (code == null) {
            return GPU_PROCESSING_FAILED;
        }
        try {
            return ProcessingErrorCode.valueOf(code);
        } catch (IllegalArgumentException ex) {
            return GPU_PROCESSING_FAILED;
        }
    }
}
