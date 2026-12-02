/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para filtro de Media (Box Blur) en color RGB.
 * Responsable: Karen.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, int radius).
 * Regla de Dependencia: Código nativo CUDA C (__global__) compilado y ejecutado
 *   exclusivamente en GPU a través de PyCUDA SourceModule.
 *
 * Especificación:
 * - Ventana cuadrada (2*radius + 1) x (2*radius + 1) aplicada por canal RGB.
 * - Bordes: clamp-to-edge (sin marcos oscuros en fotos de cámara).
 * - Tipos: acumulación en float32, redondeo con __float2int_rn y saturación [0, 255].
 * - Índices en size_t para soportar imágenes hasta 4096x4096x3 sin desbordamiento.
 */

__device__ __forceinline__ int mean_clamp_i(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ unsigned char mean_to_u8(float v) {
    float clamped = fminf(fmaxf(v, 0.0f), 255.0f);
    return (unsigned char)__float2int_rn(clamped);
}

extern "C" __global__ void mean_filter_kernel(
    const unsigned char* input,
    unsigned char* output,
    int width,
    int height,
    int channels,
    int radius
) {
    const int x = blockIdx.x * blockDim.x + threadIdx.x;
    const int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= width || y >= height) {
        return;
    }

    const int side = 2 * radius + 1;
    const float inv_area = 1.0f / (float)(side * side);
    const size_t out_base = ((size_t)y * (size_t)width + (size_t)x) * (size_t)channels;

    for (int c = 0; c < channels; ++c) {
        float acc = 0.0f;
        for (int dy = -radius; dy <= radius; ++dy) {
            const int ny = mean_clamp_i(y + dy, 0, height - 1);
            const size_t row_offset = (size_t)ny * (size_t)width;
            for (int dx = -radius; dx <= radius; ++dx) {
                const int nx = mean_clamp_i(x + dx, 0, width - 1);
                const size_t idx = (row_offset + (size_t)nx) * (size_t)channels + (size_t)c;
                acc += (float)input[idx];
            }
        }
        output[out_base + (size_t)c] = mean_to_u8(acc * inv_area);
    }
}
