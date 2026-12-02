/**
 * Capa: Infrastructure (Outbound DTOs)
 * Responsabilidad: Formato JSON de ms-gpu-pycuda según docs/architecture/openapi.yaml
 *   (GpuProcessResult, GpuError, FilterDescriptor, GpuMetrics).
 * Regla de Dependencia: Solo anotaciones Jackson; el adaptador los traduce al dominio.
 */
package ec.edu.ups.processing.infrastructure.adapter.out.gpu;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.processing.domain.model.Dim3;
import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.GpuMetrics;
import java.util.List;
import java.util.Map;

final class GpuDtos {

    private GpuDtos() {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record MetricsDto(int imageWidth, int imageHeight, Dim3 blockDim, Dim3 gridDim, long totalThreads,
                      double kernelTimeMs, Double transferTimeMs, Double queueWaitMs, String deviceName) {
        GpuMetrics toDomain() {
            return new GpuMetrics(imageWidth, imageHeight, blockDim, gridDim, totalThreads, kernelTimeMs,
                    transferTimeMs, queueWaitMs, deviceName);
        }
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record ResultDto(String contentType, int width, int height, long sizeBytes, String downloadPath) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record ProcessResponse(String requestId, String status, String filterCode, Map<String, Number> parameters,
                           MetricsDto gpuMetrics, ResultDto result) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record ErrorResponse(String requestId, String status, String errorCode, String message,
                         Boolean metricsAvailable, MetricsDto gpuMetrics) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record ParameterDto(String name, String type, @JsonProperty("default") Double defaultValue, Double min,
                        Double max, List<Double> allowedValues, String description) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record FilterDto(String code, String displayName, String description, String kind, List<ParameterDto> parameters) {
        FilterDescriptor toDomain() {
            List<FilterDescriptor.Parameter> params = parameters == null ? List.of() : parameters.stream()
                    .map(p -> new FilterDescriptor.Parameter(p.name(), p.type(), p.defaultValue(), p.min(), p.max(),
                            p.allowedValues(), p.description()))
                    .toList();
            return new FilterDescriptor(code, displayName, description, kind, params);
        }
    }
}
