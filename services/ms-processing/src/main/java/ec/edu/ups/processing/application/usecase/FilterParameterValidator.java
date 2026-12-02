/**
 * Capa: Application (Validation)
 * Responsabilidad: Validar filtro y parámetros contra el catálogo publicado por
 *   ms-gpu-pycuda ANTES de crear la solicitud, para no generar jobs FAILED por
 *   errores del cliente. ms-gpu-pycuda vuelve a validar (defensa en profundidad);
 *   la fuente de verdad es su FILTER_REGISTRY.
 * Regla de Dependencia: Solo dominio.
 */
package ec.edu.ups.processing.application.usecase;

import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.FilterParameters;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import java.util.List;
import java.util.Map;

final class FilterParameterValidator {

    private FilterParameterValidator() {
    }

    static FilterDescriptor validate(List<FilterDescriptor> catalog, String filterCode, FilterParameters parameters) {
        FilterDescriptor descriptor = catalog.stream()
                .filter(d -> d.code().equals(filterCode))
                .findFirst()
                .orElseThrow(() -> new ProcessingException(ProcessingErrorCode.UNKNOWN_FILTER,
                        "Filtro desconocido: " + filterCode + "."));

        for (Map.Entry<String, Number> entry : parameters.provided().entrySet()) {
            String name = entry.getKey();
            double value = entry.getValue().doubleValue();
            FilterDescriptor.Parameter spec = descriptor.parameters().stream()
                    .filter(p -> p.name().equals(name))
                    .findFirst()
                    .orElseThrow(() -> invalid("El filtro " + filterCode + " no admite el parámetro '" + name + "'."));
            if (!Double.isFinite(value)) {
                throw invalid("'" + name + "' debe ser un número finito.");
            }
            if ("int".equals(spec.type()) && value != Math.rint(value)) {
                throw invalid("'" + name + "' debe ser entero.");
            }
            if ((spec.min() != null && value < spec.min()) || (spec.max() != null && value > spec.max())) {
                throw invalid("'" + name + "'=" + format(value) + " fuera de rango [" + format(spec.min()) + ", "
                        + format(spec.max()) + "] para " + filterCode + ".");
            }
            if (spec.allowedValues() != null && !spec.allowedValues().isEmpty()
                    && spec.allowedValues().stream().noneMatch(v -> v == value)) {
                throw invalid("'" + name + "'=" + format(value) + " no permitido para " + filterCode
                        + ". Valores: " + spec.allowedValues().stream().map(FilterParameterValidator::format).toList() + ".");
            }
        }
        return descriptor;
    }

    private static ProcessingException invalid(String message) {
        return new ProcessingException(ProcessingErrorCode.INVALID_PARAMETERS, message);
    }

    private static String format(Double v) {
        if (v == null) {
            return "-";
        }
        return v == Math.rint(v) ? String.valueOf(v.longValue()) : String.valueOf(v);
    }
}
