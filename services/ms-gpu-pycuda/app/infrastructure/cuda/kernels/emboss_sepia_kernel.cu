/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para EXTRA_2 (emboss_sepia_filter_kernel):
 *   transformación direccional de relieve asimétrico (Emboss con offset +128)
 *   combinada con proyección cromática cálida (Sepia) por hilo en GPU.
 * Responsable: Andrés.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, <kernel_args>). Registro:
 *   FILTER_REGISTRY["EXTRA_2"] -> kernel_args = (float intensity).
 * Regla de Dependencia: Código nativo CUDA C (__global__) compilado mediante
 *   PyCUDA SourceModule. Opera únicamente sobre buffers de memoria en GPU
 *   (VRAM) sin dependencias de librerías de host.
 *
 * ---------------------------------------------------------------------------
 * Operación (dos etapas fusionadas en un único kernel, sin buffer intermedio):
 *
 * 1) CONVOLUCIÓN - relieve direccional (diagonal sup-izq -> inf-der), por canal:
 *        M = [ -1 -1  0 ]
 *            [ -1  0  1 ]      suma(M) = 0  -> zonas planas = 0
 *            [  0  1  1 ]
 *        E_c(x,y) = clamp( 128 + intensity * sum_{i,j} M[i][j] * I_c(x+j, y+i), 0, 255 )
 *    El offset +128 lleva las zonas planas a gris medio; los bordes que suben
 *    en la dirección de M quedan claros y los que bajan, oscuros.
 *
 * 2) TRANSFORMACIÓN DE COLOR - matriz sepia (Microsoft/W3C) sobre E:
 *        R' = 0.393 R + 0.769 G + 0.189 B
 *        G' = 0.349 R + 0.686 G + 0.168 B
 *        B' = 0.272 R + 0.534 G + 0.131 B        -> saturación a [0,255]
 *
 * Resultado esperado: una zona uniforme da E = (128,128,128) y la salida
 * (173,154,120): un tono cálido medio. Los contornos aparecen en relieve.
 *
 * Bordes: replicación del píxel de borde (clamp-to-edge) en x e y, así que no
 *   se generan marcos negros artificiales.
 * Tipos: lectura uint8 -> acumulación en float32 -> saturación + redondeo
 *   (__float2int_rn) a uint8. Los índices usan size_t para evitar overflow.
 * Paralelización: un hilo por píxel (x, y) en una grilla 2D; cada hilo lee su
 *   vecindad 3x3 (9 x 3 lecturas, coalescidas por filas) y escribe 3 bytes.
 *   Los hilos fuera de la imagen salen por el guard de límites.
 */

__device__ __forceinline__ int clamp_int(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ float clamp_byte(float v) {
    return fminf(fmaxf(v, 0.0f), 255.0f);
}

extern "C" __global__ void emboss_sepia_filter_kernel(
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

    const float M[3][3] = {
        {-1.0f, -1.0f, 0.0f},
        {-1.0f,  0.0f, 1.0f},
        { 0.0f,  1.0f, 1.0f},
    };

    // Etapa 1: convolución direccional por canal (R, G, B).
    float acc[3] = {0.0f, 0.0f, 0.0f};
    for (int dy = -1; dy <= 1; ++dy) {
        const int sy = clamp_int(y + dy, 0, height - 1);
        for (int dx = -1; dx <= 1; ++dx) {
            const float w = M[dy + 1][dx + 1];
            if (w == 0.0f) {
                continue;
            }
            const int sx = clamp_int(x + dx, 0, width - 1);
            const size_t src = ((size_t)sy * width + sx) * channels;
            acc[0] += w * input[src + 0];
            acc[1] += w * input[src + 1];
            acc[2] += w * input[src + 2];
        }
    }
    const float r = clamp_byte(128.0f + intensity * acc[0]);
    const float g = clamp_byte(128.0f + intensity * acc[1]);
    const float b = clamp_byte(128.0f + intensity * acc[2]);

    // Etapa 2: proyección cromática sepia.
    const size_t dst = ((size_t)y * width + x) * channels;
    output[dst + 0] = (unsigned char)__float2int_rn(clamp_byte(0.393f * r + 0.769f * g + 0.189f * b));
    output[dst + 1] = (unsigned char)__float2int_rn(clamp_byte(0.349f * r + 0.686f * g + 0.168f * b));
    output[dst + 2] = (unsigned char)__float2int_rn(clamp_byte(0.272f * r + 0.534f * g + 0.131f * b));
}
