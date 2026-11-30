/**
 * Capa: Infrastructure (CUDA C/C++ Device Kernel)
 * Responsabilidad: Kernel CUDA propio para el efecto institucional obligatorio
 *   de la UPS: "Semitono UPS". La foto se reconstruye como puntos de tinta Azul
 *   UPS sobre papel Dorado UPS claro (semitono de imprenta, grilla a 45°) y se
 *   compone el logo institucional como marca de agua (esquina inferior derecha).
 * Responsable: Andrés.
 * Contrato: firma fija definida en app/application/filter_registry.py
 *   (input, output, width, height, channels, <kernel_args>, <assets>).
 *   Registro: FILTER_REGISTRY["UPS_IDENTITY"] -> kernel_args =
 *   (int cell_size, float logo_opacity); assets = ("ups_logo",) -> logo RGBA
 *   uint8 cargado una vez en VRAM desde assets/ups_logo.png (Pillow solo lo
 *   decodifica; el escalado y la mezcla ocurren aquí).
 * Regla de Dependencia: Código nativo CUDA C (__global__) ejecutado en la GPU.
 *   Toda la transformación cromática institucional y composición visual debe
 *   ocurrir en paralelo dentro de este kernel, prohibiendo post-procesado en
 *   CPU con Pillow/OpenCV.
 *
 * ---------------------------------------------------------------------------
 * Tipo de operación: TRANSFORMACIÓN GEOMÉTRICA + DE COLOR (semitono) y
 * COMPOSICIÓN alfa (logo). No es una convolución.
 *
 * Etapa 1 - Semitono (un hilo por píxel de salida):
 *   a) Coordenadas rotadas 45°:  u = (x+y)/√2,  v = (y-x)/√2  (centro de píxel).
 *   b) Celda S x S en (u,v); centro de celda (cu,cv) y su posición en la imagen
 *      (cx,cy) = ((cu-cv)/√2, (cu+cv)/√2).
 *   c) Luminancia media 3x3 en el centro (clamp-to-edge):
 *      Y = 0.299 R + 0.587 G + 0.114 B;  oscuridad k = 1 - Y/255.
 *   d) Radio del punto: r = 0.59 * S * sqrt(k)  (área del punto ∝ oscuridad;
 *      0.59*S hace que en negro puro los puntos casi se toquen).
 *   e) Cobertura con antialiasing de 1 px:
 *      cov = clamp(r + 0.5 - d, 0, 1) * min(1, 2r),  d = |(u,v)-(cu,cv)|
 *      (el factor min(1,2r) garantiza cobertura 0 cuando r = 0).
 *   f) color = PAPEL + cov * (TINTA - PAPEL)
 *      TINTA = Azul UPS  #002855 = (0, 40, 85)
 *      PAPEL = 0.28*Dorado UPS #F2A900 + 0.72*Blanco = (251.4, 230.9, 183.6)
 *
 * Etapa 2 - Placa institucional con el logo (esquina inferior derecha):
 *   Caja del logo: ancho = 30% del ancho de la imagen, alto según la proporción
 *   del logo. Placa = caja + margen interno pad = 6% del ancho de la caja.
 *   Margen exterior = 3% del lado menor.
 *   a) placa = PAPEL; dentro de la caja, con muestreo bilineal del logo RGBA:
 *        placa = PAPEL + (A_logo/255) * (RGB_logo - PAPEL)
 *   b) salida = semitono + logo_opacity * (placa - semitono)
 *   Fuera de la placa la salida es exactamente la del semitono. La placa de
 *   papel garantiza que el logo (azul) contraste con los puntos azules.
 *
 * Resultados esperados (pruebas):
 *   - Imagen blanca, logo_opacity = 0  -> todo PAPEL (251, 231, 184).
 *   - Imagen negra: el centro de cada celda es TINTA exacta (0, 40, 85).
 *   - Con logo opaco y logo_opacity = a: en la caja del logo
 *     salida = semitono + a*(logo - semitono); en el margen de la placa
 *     salida = semitono + a*(PAPEL - semitono); fuera, sin cambios.
 * Tipos: float32 para coordenadas y mezcla; salida saturada y redondeada con
 *   __float2int_rn. Índices size_t.
 */

#define UPS_INK_R 0.0f
#define UPS_INK_G 40.0f
#define UPS_INK_B 85.0f
#define UPS_PAPER_R 251.36f
#define UPS_PAPER_G 230.92f
#define UPS_PAPER_B 183.60f
#define INV_SQRT2 0.70710678f

__device__ __forceinline__ int ups_clamp_int(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__device__ __forceinline__ unsigned char ups_to_byte(float v) {
    return (unsigned char)__float2int_rn(fminf(fmaxf(v, 0.0f), 255.0f));
}

// Muestreo bilineal de un canal del logo (coordenadas en píxeles del logo).
__device__ float ups_sample_logo(const unsigned char* logo, int lw, int lh, int lc,
                                 float fx, float fy, int channel) {
    fx = fminf(fmaxf(fx, 0.0f), (float)(lw - 1));
    fy = fminf(fmaxf(fy, 0.0f), (float)(lh - 1));
    const int x0 = (int)floorf(fx), y0 = (int)floorf(fy);
    const int x1 = min(x0 + 1, lw - 1), y1 = min(y0 + 1, lh - 1);
    const float tx = fx - x0, ty = fy - y0;
    const float p00 = logo[((size_t)y0 * lw + x0) * lc + channel];
    const float p10 = logo[((size_t)y0 * lw + x1) * lc + channel];
    const float p01 = logo[((size_t)y1 * lw + x0) * lc + channel];
    const float p11 = logo[((size_t)y1 * lw + x1) * lc + channel];
    return (p00 * (1.0f - tx) + p10 * tx) * (1.0f - ty) + (p01 * (1.0f - tx) + p11 * tx) * ty;
}

extern "C" __global__ void ups_identity_filter_kernel(
    const unsigned char* input,
    unsigned char* output,
    int width,
    int height,
    int channels,
    int cell_size,
    float logo_opacity,
    const unsigned char* logo,
    int logo_width,
    int logo_height,
    int logo_channels
) {
    const int x = blockIdx.x * blockDim.x + threadIdx.x;
    const int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= width || y >= height) {
        return;
    }

    // ---------------- Etapa 1: semitono en grilla rotada 45° ----------------
    const float S = (float)cell_size;
    const float px = x + 0.5f, py = y + 0.5f;
    const float u = (px + py) * INV_SQRT2;
    const float v = (py - px) * INV_SQRT2;
    const float cu = (floorf(u / S) + 0.5f) * S;
    const float cv = (floorf(v / S) + 0.5f) * S;
    const float cx = (cu - cv) * INV_SQRT2;
    const float cy = (cu + cv) * INV_SQRT2;

    const int ix = (int)floorf(cx), iy = (int)floorf(cy);
    float lum = 0.0f;
    for (int dy = -1; dy <= 1; ++dy) {
        const int sy = ups_clamp_int(iy + dy, 0, height - 1);
        for (int dx = -1; dx <= 1; ++dx) {
            const int sx = ups_clamp_int(ix + dx, 0, width - 1);
            const size_t s = ((size_t)sy * width + sx) * channels;
            lum += 0.299f * input[s] + 0.587f * input[s + 1] + 0.114f * input[s + 2];
        }
    }
    const float darkness = fmaxf(0.0f, 1.0f - (lum / 9.0f) / 255.0f);
    const float radius = 0.59f * S * sqrtf(darkness);
    const float du = u - cu, dv = v - cv;
    const float dist = sqrtf(du * du + dv * dv);
    const float cover = fminf(fmaxf(radius + 0.5f - dist, 0.0f), 1.0f) * fminf(1.0f, 2.0f * radius);

    float r = UPS_PAPER_R + cover * (UPS_INK_R - UPS_PAPER_R);
    float g = UPS_PAPER_G + cover * (UPS_INK_G - UPS_PAPER_G);
    float b = UPS_PAPER_B + cover * (UPS_INK_B - UPS_PAPER_B);

    // ---------------- Etapa 2: placa institucional con el logo UPS -----------
    if (logo_opacity > 0.0f && logo_width > 0 && logo_height > 0) {
        const int box_w = max(1, __float2int_rn(0.30f * width));
        const int box_h = max(1, __float2int_rn((float)box_w * logo_height / logo_width));
        const int pad = max(1, __float2int_rn(0.06f * box_w));
        const int margin = __float2int_rn(0.03f * min(width, height));
        const int px0 = width - margin - box_w - 2 * pad;     // placa
        const int py0 = height - margin - box_h - 2 * pad;
        const int px1 = width - margin;
        const int py1 = height - margin;
        if (x >= px0 && x < px1 && y >= py0 && y < py1) {
            // Placa = papel; dentro de la caja del logo: papel + A*(logo - papel).
            float br = UPS_PAPER_R, bg = UPS_PAPER_G, bb = UPS_PAPER_B;
            const int lx0 = px0 + pad, ly0 = py0 + pad;
            if (x >= lx0 && x < lx0 + box_w && y >= ly0 && y < ly0 + box_h) {
                const float fx = ((x - lx0) + 0.5f) * logo_width / box_w - 0.5f;
                const float fy = ((y - ly0) + 0.5f) * logo_height / box_h - 0.5f;
                const float a = logo_channels >= 4
                    ? ups_sample_logo(logo, logo_width, logo_height, logo_channels, fx, fy, 3) / 255.0f
                    : 1.0f;
                br += a * (ups_sample_logo(logo, logo_width, logo_height, logo_channels, fx, fy, 0) - br);
                bg += a * (ups_sample_logo(logo, logo_width, logo_height, logo_channels, fx, fy, 1) - bg);
                bb += a * (ups_sample_logo(logo, logo_width, logo_height, logo_channels, fx, fy, 2) - bb);
            }
            // Salida = semitono + opacidad * (placa - semitono).
            r += logo_opacity * (br - r);
            g += logo_opacity * (bg - g);
            b += logo_opacity * (bb - b);
        }
    }

    const size_t dst = ((size_t)y * width + x) * channels;
    output[dst + 0] = ups_to_byte(r);
    output[dst + 1] = ups_to_byte(g);
    output[dst + 2] = ups_to_byte(b);
}
