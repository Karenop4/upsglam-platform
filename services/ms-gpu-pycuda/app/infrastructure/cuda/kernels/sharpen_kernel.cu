/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para filtro de Nitidez (Sharpen) en color RGB.
 * Responsable: Karen.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, float intensity).
 * Regla de Dependencia: Código nativo CUDA C (__global__) compilado en tiempo
 *   de ejecución por PyCUDA SourceModule. Opera estrictamente sobre buffers en VRAM.
 *
 * Especificación:
 * - Máscara 3x3 ponderada por intensity (suma de pesos = 1 para conservar brillo):
 *       [  0,          -intensity,        0         ]
 *       [ -intensity, 1 + 4*intensity,   -intensity ]
 *       [  0,          -intensity,        0         ]
 * - Bordes: clamp-to-edge.
 * - Tipos: float32, redondeo __float2int_rn y saturación [0, 255].
 */

__device__ __forceinline__ int sharpen_clamp_i(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ unsigned char sharpen_to_u8(float v) {
    float clamped = fminf(fmaxf(v, 0.0f), 255.0f);
    return (unsigned char)__float2int_rn(clamped);
}

extern "C" __global__ void sharpen_filter_kernel(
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

    const int xm1 = sharpen_clamp_i(x - 1, 0, width - 1);
    const int xp1 = sharpen_clamp_i(x + 1, 0, width - 1);
    const int ym1 = sharpen_clamp_i(y - 1, 0, height - 1);
    const int yp1 = sharpen_clamp_i(y + 1, 0, height - 1);

    const size_t c_idx = ((size_t)y * (size_t)width + (size_t)x) * (size_t)channels;
    const size_t l_idx = ((size_t)y * (size_t)width + (size_t)xm1) * (size_t)channels;
    const size_t r_idx = ((size_t)y * (size_t)width + (size_t)xp1) * (size_t)channels;
    const size_t t_idx = ((size_t)ym1 * (size_t)width + (size_t)x) * (size_t)channels;
    const size_t b_idx = ((size_t)yp1 * (size_t)width + (size_t)x) * (size_t)channels;

    const float center_w = 1.0f + 4.0f * intensity;

    for (int c = 0; c < channels; ++c) {
        const float center = (float)input[c_idx + (size_t)c];
        const float neighbors =
            (float)input[l_idx + (size_t)c] +
            (float)input[r_idx + (size_t)c] +
            (float)input[t_idx + (size_t)c] +
            (float)input[b_idx + (size_t)c];

        const float result = center_w * center - intensity * neighbors;
        output[c_idx + (size_t)c] = sharpen_to_u8(result);
    }
}
