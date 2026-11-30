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
 */

extern "C" __global__ void emboss_sepia_filter_kernel(
    const unsigned char* input,
    unsigned char* output,
    int width,
    int height,
    int channels,
    float intensity
) {
    // Esqueleto de kernel CUDA 2D para EXTRA_2: Relieve direccional Emboss + matriz tonal cálida
}
