/**
 * Capa: Domain (Model)
 * Responsabilidad: Métricas reales de un lanzamiento GPU reportadas por
 *   ms-gpu-pycuda (eventos CUDA). Nunca se construyen con valores inventados:
 *   si el kernel no llegó a lanzarse, la solicitud no tiene GpuMetrics.
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

public record GpuMetrics(
        int imageWidth,
        int imageHeight,
        Dim3 blockDim,
        Dim3 gridDim,
        long totalThreads,
        double kernelTimeMs,
        Double transferTimeMs,
        Double queueWaitMs,
        String deviceName
) {
}
