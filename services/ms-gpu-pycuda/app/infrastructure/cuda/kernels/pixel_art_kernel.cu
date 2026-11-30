/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para EXTRA_2 (pixel_art_filter_kernel):
 *   efecto Pixel Art / mosaico. Divide la imagen en N celdas cuadradas sobre su
 *   lado largo, calcula el color promedio de cada celda y lo cuantiza a una
 *   paleta de 16 niveles por canal (4096 colores, la "paleta de 12 bits" de las
 *   computadoras retro tipo Amiga): conserva los tonos pero con el carácter
 *   escalonado del pixel art.
 * Responsable: Andrés.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, <kernel_args>). Registro:
 *   FILTER_REGISTRY["EXTRA_2"] -> kernel_args = (int cells_long_side),
 *   block = (16,16,1), grid_for = un bloque por celda.
 * Regla de Dependencia: Código nativo CUDA C (__global__) compilado mediante
 *   PyCUDA SourceModule. Opera únicamente sobre buffers de memoria en GPU
 *   (VRAM) sin dependencias de librerías de host.
 *
 * ---------------------------------------------------------------------------
 * Tipo de operación: NO es una convolución. Es una REDUCCIÓN por bloque
 * (suma de la celda) seguida de una TRANSFORMACIÓN DE COLOR (cuantización).
 *
 * Tamaño de celda relativo a la imagen (el aspecto es igual en cualquier
 * resolución):  S = ceil(max(W, H) / N),  N = kernelSize = cells_long_side.
 *   Ej.: foto 4000x3000 con N = 80 (por defecto) -> S = 50 px -> 80 x 60 celdas.
 *
 * Distribución del trabajo:
 *   - grid = (ceil(W/S), ceil(H/S), 1): exactamente un bloque por celda.
 *   - block = 16 x 16 = 256 hilos. Como S puede ser mayor que 16, cada hilo
 *     recorre la celda con paso 16 en x e y (los hilos de un warp leen
 *     píxeles consecutivos de una fila -> accesos coalescidos) y acumula una
 *     suma parcial en registros.
 *   - Las 256 sumas parciales se guardan en memoria compartida y se reducen en
 *     árbol (8 pasos con __syncthreads()). La suma de la celda queda en s_*[0].
 *   - Cada hilo vuelve a recorrer su subconjunto de la celda para escribir el
 *     color cuantizado. Cada píxel se lee y se escribe una sola vez.
 *   - Celdas del borde derecho/inferior incompletas: solo se recorren los
 *     píxeles válidos (n = píxeles reales de la celda).
 *
 * Fórmulas (aritmética ENTERA, resultado exacto y determinista):
 *   sum_c = Σ I_c(p) sobre los n píxeles de la celda
 *   nivel_c = floor( (30*sum_c + 255*n) / (510*n) ) = round(15*media_c/255)
 *             (redondeo "half up"; nivel en 0..15)
 *   O_c = 17 * nivel_c            -> {0, 17, 34, ..., 238, 255}
 *
 * Resultado esperado: todos los píxeles de una celda tienen el mismo color,
 *   que es la media de la celda redondeada al nivel de paleta más cercano.
 *   Ej.: celda uniforme (100,100,100) -> 15*100/255 = 5.88 -> nivel 6 -> 102.
 * Rango numérico: sumas en long long (celda máx. 4096x4096 sin overflow).
 */

#define PIXEL_ART_THREADS 256
#define PIXEL_ART_LEVELS 16

extern "C" __global__ void pixel_art_filter_kernel(
    const unsigned char* input,
    unsigned char* output,
    int width,
    int height,
    int channels,
    int cells_long_side
) {
    __shared__ long long s_r[PIXEL_ART_THREADS];
    __shared__ long long s_g[PIXEL_ART_THREADS];
    __shared__ long long s_b[PIXEL_ART_THREADS];
    __shared__ int s_n[PIXEL_ART_THREADS];

    const int cell = (max(width, height) + cells_long_side - 1) / cells_long_side;
    const int x0 = blockIdx.x * cell;
    const int y0 = blockIdx.y * cell;
    const int x1 = min(x0 + cell, width);
    const int y1 = min(y0 + cell, height);
    const int tid = threadIdx.y * blockDim.x + threadIdx.x;
    const int threads = blockDim.x * blockDim.y;        // 256 (potencia de 2)

    // 1) Sumas parciales: cada hilo recorre la celda con paso blockDim.
    long long r = 0, g = 0, b = 0;
    int n = 0;
    for (int y = y0 + threadIdx.y; y < y1; y += blockDim.y) {
        for (int x = x0 + threadIdx.x; x < x1; x += blockDim.x) {
            const size_t i = ((size_t)y * width + x) * channels;
            r += input[i + 0];
            g += input[i + 1];
            b += input[i + 2];
            ++n;
        }
    }
    s_r[tid] = r;
    s_g[tid] = g;
    s_b[tid] = b;
    s_n[tid] = n;
    __syncthreads();

    // 2) Reducción en árbol en memoria compartida.
    for (int stride = threads / 2; stride > 0; stride >>= 1) {
        if (tid < stride) {
            s_r[tid] += s_r[tid + stride];
            s_g[tid] += s_g[tid + stride];
            s_b[tid] += s_b[tid + stride];
            s_n[tid] += s_n[tid + stride];
        }
        __syncthreads();
    }

    // 3) Cuantización (enteros, redondeo half-up) y escritura de la celda.
    const long long total = s_n[0];
    if (total == 0) {
        return;
    }
    const int steps = PIXEL_ART_LEVELS - 1;            // 15
    const int unit = 255 / steps;                       // 17
    const long long den = 2LL * 255 * total;
    const unsigned char qr = (unsigned char)(unit * ((2LL * steps * s_r[0] + 255 * total) / den));
    const unsigned char qg = (unsigned char)(unit * ((2LL * steps * s_g[0] + 255 * total) / den));
    const unsigned char qb = (unsigned char)(unit * ((2LL * steps * s_b[0] + 255 * total) / den));
    for (int y = y0 + threadIdx.y; y < y1; y += blockDim.y) {
        for (int x = x0 + threadIdx.x; x < x1; x += blockDim.x) {
            const size_t i = ((size_t)y * width + x) * channels;
            output[i + 0] = qr;
            output[i + 1] = qg;
            output[i + 2] = qb;
        }
    }
}
