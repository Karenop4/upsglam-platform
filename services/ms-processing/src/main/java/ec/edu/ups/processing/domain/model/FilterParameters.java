/**
 * Capa: Domain (Model)
 * Responsabilidad: Parámetros enviados por el cliente para un filtro. null =
 *   no enviado (el servicio GPU aplica el valor por defecto del filtro).
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

import java.util.LinkedHashMap;
import java.util.Map;

public record FilterParameters(Integer kernelSize, Double intensity) {

    public static final String KERNEL_SIZE = "kernelSize";
    public static final String INTENSITY = "intensity";

    /** Solo los parámetros enviados, con su nombre de contrato. */
    public Map<String, Number> provided() {
        Map<String, Number> values = new LinkedHashMap<>();
        if (kernelSize != null) {
            values.put(KERNEL_SIZE, kernelSize);
        }
        if (intensity != null) {
            values.put(INTENSITY, intensity);
        }
        return values;
    }
}
