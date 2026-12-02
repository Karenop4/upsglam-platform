/**
 * Capa: Domain (Model)
 * Responsabilidad: Estados de una solicitud de procesamiento (CHECK de
 *   processing_requests.status). Transiciones: QUEUED -> PROCESSING ->
 *   COMPLETED | FAILED; QUEUED -> FAILED si falla antes de llegar a la GPU.
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

public enum ProcessingStatus {
    QUEUED,
    PROCESSING,
    COMPLETED,
    FAILED
}
