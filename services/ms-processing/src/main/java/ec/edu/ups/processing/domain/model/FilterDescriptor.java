/**
 * Capa: Domain (Model)
 * Responsabilidad: Descripción de un filtro y sus parámetros permitidos, tal
 *   como la publica ms-gpu-pycuda (GET /internal/gpu/filters, generado desde
 *   FILTER_REGISTRY). Se usa para validar antes de crear la solicitud.
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

import java.util.List;

public record FilterDescriptor(
        String code,
        String displayName,
        String description,
        String kind,
        List<Parameter> parameters
) {

    public record Parameter(
            String name,
            String type,
            Double defaultValue,
            Double min,
            Double max,
            List<Double> allowedValues,
            String description
    ) {
    }
}
