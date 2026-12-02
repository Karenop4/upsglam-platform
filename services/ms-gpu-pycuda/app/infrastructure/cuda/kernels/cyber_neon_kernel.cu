/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para EXTRA_1 (cyber_neon_filter_kernel):
 *   efecto creativo Neón Cyber que combina aberración cromática (RGB glitch
 *   horizontal desplazado por `shift_px`), gradación synthwave con scanlines y
 *   contornos neón eléctrico cian/magenta calculados con gradiente 2D de Sobel.
 * Responsable: Karen.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, int shift_px, float intensity).
 * Regla de Dependencia: Código nativo CUDA C (__global__) compilado mediante
 *   PyCUDA SourceModule sobre buffers en VRAM.
 */

__device__ __forceinline__ int cn_clamp_i(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ unsigned char cn_to_u8(float v) {
    float clamped = fminf(fmaxf(v, 0.0f), 255.0f);
    return (unsigned char)__float2int_rn(clamped);
}

__device__ __forceinline__ float cn_luma(const unsigned char* input, size_t idx) {
    return 0.299f * (float)input[idx]
         + 0.587f * (float)input[idx + 1]
         + 0.114f * (float)input[idx + 2];
}

extern "C" __global__ void cyber_neon_filter_kernel(
    const unsigned char* input,
    unsigned char* output,
    int width,
    int height,
    int channels,
    int shift_px,
    float intensity
) {
    const int x = blockIdx.x * blockDim.x + threadIdx.x;
    const int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= width || y >= height) {
        return;
    }

    // 1. Aberración cromática (RGB Split horizontal) + tono synthwave + scanlines
    const int xr = cn_clamp_i(x + shift_px, 0, width - 1);
    const int xb = cn_clamp_i(x - shift_px, 0, width - 1);
    const size_t row = (size_t)y * (size_t)width;
    const size_t idx_r = (row + (size_t)xr) * (size_t)channels;
    const size_t idx_c = (row + (size_t)x)  * (size_t)channels;
    const size_t idx_b = (row + (size_t)xb) * (size_t)channels;

    const float scan = ((y & 3) == 0) ? 0.88f : 1.0f;
    const float base_r = (float)input[idx_r]     * 0.72f * scan;
    const float base_g = (float)input[idx_c + 1] * 0.56f * scan;
    const float base_b = (float)input[idx_b + 2] * 0.88f * scan;

    // 2. Gradiente 2D de Sobel sobre luminancia para halo neón eléctrico
    const int xm1 = cn_clamp_i(x - 1, 0, width - 1);
    const int xp1 = cn_clamp_i(x + 1, 0, width - 1);
    const int ym1 = cn_clamp_i(y - 1, 0, height - 1);
    const int yp1 = cn_clamp_i(y + 1, 0, height - 1);

    const float l_tl = cn_luma(input, ((size_t)ym1 * (size_t)width + (size_t)xm1) * (size_t)channels);
    const float l_tc = cn_luma(input, ((size_t)ym1 * (size_t)width + (size_t)x)   * (size_t)channels);
    const float l_tr = cn_luma(input, ((size_t)ym1 * (size_t)width + (size_t)xp1) * (size_t)channels);
    const float l_ml = cn_luma(input, ((size_t)y   * (size_t)width + (size_t)xm1) * (size_t)channels);
    const float l_mr = cn_luma(input, ((size_t)y   * (size_t)width + (size_t)xp1) * (size_t)channels);
    const float l_bl = cn_luma(input, ((size_t)yp1 * (size_t)width + (size_t)xm1) * (size_t)channels);
    const float l_bc = cn_luma(input, ((size_t)yp1 * (size_t)width + (size_t)x)   * (size_t)channels);
    const float l_br = cn_luma(input, ((size_t)yp1 * (size_t)width + (size_t)xp1) * (size_t)channels);

    const float gx = (-l_tl + l_tr) + (-2.0f * l_ml + 2.0f * l_mr) + (-l_bl + l_br);
    const float gy = (-l_tl - 2.0f * l_tc - l_tr) + (l_bl + 2.0f * l_bc + l_br);
    const float mag = sqrtf(gx * gx + gy * gy);
    const float edge = fminf(mag / 255.0f, 1.5f) * intensity;

    // 3. Mezcla dinámica entre Cian Eléctrico (0, 245, 255) y Magenta Neón (255, 40, 210)
    const float t = 0.5f + 0.5f * sinf(atan2f(gy, gx) + (float)x * 0.01f);
    const float neon_r = t * 255.0f;
    const float neon_g = (1.0f - t) * 245.0f + t * 40.0f;
    const float neon_b = (1.0f - t) * 255.0f + t * 210.0f;

    output[idx_c]     = cn_to_u8(base_r + edge * neon_r);
    output[idx_c + 1] = cn_to_u8(base_g + edge * neon_g);
    output[idx_c + 2] = cn_to_u8(base_b + edge * neon_b);
}
