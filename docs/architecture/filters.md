<!--
Capa: Domain & Infrastructure Documentation
Responsabilidad: Documentar matemáticamente y arquitectónicamente los 6 filtros
  CUDA propios (incluyendo la distinción explícita entre EXTRA_1 y EXTRA_2) y el
  contrato de firma fija que todos los kernels deben cumplir.
Regla de Dependencia: Referencia técnica para los archivos .cu en
  services/ms-gpu-pycuda/app/infrastructure/cuda/kernels/ y para
  services/ms-gpu-pycuda/app/application/filter_registry.py (fuente de verdad).
-->
# Catálogo de los 6 Filtros CUDA Propios

| Código | Archivo `.cu` | Función `__global__` | Tipo | Parámetros (default · rango) | Responsable |
|---|---|---|---|---|---|
| `MEDIA` | `mean_kernel.cu` | `mean_filter_kernel` | Convolución | `kernelSize` 5 · {3,5,…,15} → `int radius` | Karen |
| `NITIDEZ` | `sharpen_kernel.cu` | `sharpen_filter_kernel` | Convolución | `intensity` 1.0 · [0.1, 5.0] | Karen |
| `LAPLACIANO` | `laplacian_kernel.cu` | `laplacian_filter_kernel` | Convolución | — | Karen |
| `EXTRA_1` | `sobel_kernel.cu` | `sobel_gradient_filter_kernel` | Convolución no lineal | `intensity` 1.0 · [0.1, 5.0] | Karen |
| `UPS_IDENTITY` | `ups_identity_kernel.cu` | `ups_identity_filter_kernel` | Transformación de color + composición | `intensity` 0.85 · [0.0, 1.0] + asset `ups_logo` | Andrés |
| `EXTRA_2` | `emboss_sepia_kernel.cu` | `emboss_sepia_filter_kernel` | Convolución + transformación de color | `intensity` 1.0 · [0.1, 3.0] | Andrés |

## Contrato de firma fija

Todos los kernels reciben primero los mismos 5 argumentos; después, los escalares
declarados en `FilterSpec.kernel_args` (en orden) y, por último, 4 argumentos por
cada asset declarado en `FilterSpec.assets`:

```c
extern "C" __global__ void <function_name>(
    const unsigned char* input,   // RGB entrelazado (HWC, uint8)
    unsigned char*       output,  // mismo tamaño que input
    int width, int height,
    int channels,                 // siempre 3: ImageIOAdapter normaliza a RGB
    /* kernel_args… */            // p. ej. int radius | float intensity
    /* por asset: const unsigned char* asset, int asset_w, int asset_h, int asset_ch */
);
```

- Lanzamiento 2D: `block = (16,16,1)`, `grid = (ceil(w/16), ceil(h/16), 1)`; un hilo por píxel.
- Cada kernel debe proteger el acceso con `if (x >= width || y >= height) return;`.
- `totalThreads = grid.x·grid.y·grid.z · block.x·block.y·block.z` (incluye los hilos del guard).
- Para conectar un kernel solo se edita su `.cu` y su entrada en `FILTER_REGISTRY`.
  No hace falta tocar `routes.py` ni `ImageProcessorUseCase`.
- `services/ms-gpu-pycuda/tests/test_filter_registry.py` verifica que la firma de
  cada `.cu` coincide con lo declarado en el registro (se ejecuta sin GPU:
  `python -m unittest discover -s tests` desde `services/ms-gpu-pycuda`).

## Descripción de cada filtro

1. **`MEDIA`**: suavizado por promedio aritmético en una ventana $(2r+1)\times(2r+1)$.
2. **`NITIDEZ`**: realce de altas frecuencias ponderado por `intensity`.
3. **`LAPLACIANO`**: operador diferencial de segundo orden $\nabla^2 I$ para detectar bordes en todas las direcciones.
4. **`UPS_IDENTITY`**: efecto institucional obligatorio de la Universidad Politécnica Salesiana. Hace un mapeo cromático duotono (Azul UPS `#002855` y Dorado UPS `#F2A900`), aplica una viñeta radial y superpone con mezcla alfa el sello o logo institucional (`assets/ups_logo.png`). Todo ocurre en la GPU; Pillow solo decodifica el logo una vez.
5. **`EXTRA_1`**: operador no lineal que calcula la magnitud del gradiente de Sobel, $G = \sqrt{G_x^2 + G_y^2}$. No es una máscara lineal única, sino la combinación cuadrática de dos derivadas direccionales.
6. **`EXTRA_2`** (implementado): dos etapas fusionadas en un único kernel, sin buffer intermedio.
   - **Etapa 1, convolución direccional** por canal:

     $M = \begin{bmatrix}-1&-1&0\\-1&0&1\\0&1&1\end{bmatrix}$ (suma 0), con $E_c = \mathrm{clamp}(128 + \text{intensity}\cdot\sum M\cdot I_c,\ 0,\ 255)$.
   - **Etapa 2, transformación de color** con la matriz sepia:

     $R' = 0.393R + 0.769G + 0.189B$, $G' = 0.349R + 0.686G + 0.168B$, $B' = 0.272R + 0.534G + 0.131B$, con saturación a $[0, 255]$.
   - **Bordes:** replicación (clamp-to-edge).
   - **Tipos:** uint8, se acumula en float32 y se redondea (`__float2int_rn`).
   - **Resultado conocido:** una imagen uniforme da $(173, 154, 120)$.
   - **Validación:** contra una referencia NumPy en tamaños 1×1, 17×33, 64×50 y 300×257, con diferencia máxima ≤ 1 (redondeo float32). Ver `tests/test_gpu_kernels.py`.

> Pendiente por kernel (cada responsable): coeficientes, tratamiento de bordes,
> tipos numéricos/saturación y la prueba con entrada pequeña de resultado conocido.
