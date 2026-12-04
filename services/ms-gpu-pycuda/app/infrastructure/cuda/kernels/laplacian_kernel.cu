/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para filtro Laplaciano (detección de bordes
 *   en color RGB).
 * Responsable: Karen.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels).
 * Regla de Dependencia: Código nativo CUDA C (__global__) invocado desde el
 *   adaptador CUDA de Infrastructure sobre buffers en VRAM.
 *
 * Especificación:
 * - Operador Laplaciano 3x3 8-conectado por canal RGB:
 *       [ -1, -1, -1 ]
 *       [ -1,  8, -1 ]
 *       [ -1, -1, -1 ]
 * - Magnitud |∇²I| con fabsf() para conservar bordes positivos y negativos en color.
 * - Bordes: clamp-to-edge.
 * - Tipos: float32, redondeo __float2int_rn y saturación [0, 255].
 */

__device__ __forceinline__ int lap_clamp_i(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ unsigned char lap_to_u8(float v) {
    float clamped = fminf(fmaxf(v, 0.0f), 255.0f);
    return (unsigned char)__float2int_rn(clamped);
}

extern "C" __global__ void laplacian_filter_kernel(
    const unsigned char* input,
    unsigned char* output,
    int width,
    int height,
    int channels,
    float intensity
) {
    const int x = blockIdx.x * blockDim.x + threadIdx.x;
    const int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= width || y >= height) {
        return;
    }

    const size_t out_base = ((size_t)y * (size_t)width + (size_t)x) * (size_t)channels;

    for (int c = 0; c < channels; ++c) {
        float neighbor_sum = 0.0f;
        for (int dy = -1; dy <= 1; ++dy) {
            const int ny = lap_clamp_i(y + dy, 0, height - 1);
            const size_t row_offset = (size_t)ny * (size_t)width;
            for (int dx = -1; dx <= 1; ++dx) {
                if (dx == 0 && dy == 0) {
                    continue;
                }
                const int nx = lap_clamp_i(x + dx, 0, width - 1);
                const size_t idx = (row_offset + (size_t)nx) * (size_t)channels + (size_t)c;
                neighbor_sum += (float)input[idx];
            }
        }
        const float center = (float)input[out_base + (size_t)c];
        const float response = intensity * fabsf(8.0f * center - neighbor_sum);
        output[out_base + (size_t)c] = lap_to_u8(response);
    }
}
