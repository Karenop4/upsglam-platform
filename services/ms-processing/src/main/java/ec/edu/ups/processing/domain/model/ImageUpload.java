/**
 * Capa: Domain (Model)
 * Responsabilidad: Imagen recibida del cliente ya leída en memoria (máx.
 *   GPU_MAX_FILE_SIZE_MB) junto con su formato real detectado.
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

public record ImageUpload(byte[] bytes, ImageFormat format) {
}
