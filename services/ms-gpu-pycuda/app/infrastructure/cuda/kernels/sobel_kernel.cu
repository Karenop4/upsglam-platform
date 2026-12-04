/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para EXTRA_1 (sobel_gradient_filter_kernel):
 *   operador no lineal de magnitud de gradiente ortogonal 2D de Sobel
 *   G = intensity * sqrt(Gx^2 + Gy^2) aplicado por canal RGB para contornos
 *   luminosos a color.
 * Responsable: Karen.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, float intensity).
 * Regla de Dependencia: Código nativo CUDA C (__global__) compilado mediante
 *   PyCUDA SourceModule sobre buffers en VRAM.
 *
 * Especificación:
 * - Máscaras Sobel 3x3:
 *       Gx = [ -1,  0, +1 ]     Gy = [ -1, -2, -1 ]
 *            [ -2,  0, +2 ]          [  0,  0,  0 ]
 *            [ -1,  0, +1 ]          [ +1, +2, +1 ]
 * - Magnitud no lineal por canal: G = intensity * sqrtf(Gx*Gx + Gy*Gy).
 * - Bordes: clamp-to-edge.
 * - Tipos: float32, redondeo __float2int_rn y saturación [0, 255].
 */

__device__ __forceinline__ int sobel_clamp_i(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ unsigned char sobel_to_u8(float v) {
    float clamped = fminf(fmaxf(v, 0.0f), 255.0f);
    return (unsigned char)__float2int_rn(clamped);
}

extern "C" __global__ void sobel_gradient_filter_kernel(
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

    const int xm1 = sobel_clamp_i(x - 1, 0, width - 1);
    const int xp1 = sobel_clamp_i(x + 1, 0, width - 1);
    const int ym1 = sobel_clamp_i(y - 1, 0, height - 1);
    const int yp1 = sobel_clamp_i(y + 1, 0, height - 1);

    const size_t tl = ((size_t)ym1 * (size_t)width + (size_t)xm1) * (size_t)channels;
    const size_t tc = ((size_t)ym1 * (size_t)width + (size_t)x)   * (size_t)channels;
    const size_t tr = ((size_t)ym1 * (size_t)width + (size_t)xp1) * (size_t)channels;
    const size_t ml = ((size_t)y   * (size_t)width + (size_t)xm1) * (size_t)channels;
    const size_t mr = ((size_t)y   * (size_t)width + (size_t)xp1) * (size_t)channels;
    const size_t bl = ((size_t)yp1 * (size_t)width + (size_t)xm1) * (size_t)channels;
    const size_t bc = ((size_t)yp1 * (size_t)width + (size_t)x)   * (size_t)channels;
    const size_t br = ((size_t)yp1 * (size_t)width + (size_t)xp1) * (size_t)channels;
    const size_t out_base = ((size_t)y * (size_t)width + (size_t)x) * (size_t)channels;

    for (int c = 0; c < channels; ++c) {
        const float p_tl = (float)input[tl + (size_t)c];
        const float p_tc = (float)input[tc + (size_t)c];
        const float p_tr = (float)input[tr + (size_t)c];
        const float p_ml = (float)input[ml + (size_t)c];
        const float p_mr = (float)input[mr + (size_t)c];
        const float p_bl = (float)input[bl + (size_t)c];
        const float p_bc = (float)input[bc + (size_t)c];
        const float p_br = (float)input[br + (size_t)c];

        const float gx = (-p_tl + p_tr) + (-2.0f * p_ml + 2.0f * p_mr) + (-p_bl + p_br);
        const float gy = (-p_tl - 2.0f * p_tc - p_tr) + (p_bl + 2.0f * p_bc + p_br);
        const float mag = intensity * sqrtf(gx * gx + gy * gy);

        output[out_base + (size_t)c] = sobel_to_u8(mag);
    }
}
