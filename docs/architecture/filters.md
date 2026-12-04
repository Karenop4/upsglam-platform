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
| `LAPLACIANO` | `laplacian_kernel.cu` | `laplacian_filter_kernel` | Convolución | `intensity` 1.0 · [0.2, 3.0] | Karen |
| `EXTRA_1` | `cyber_neon_kernel.cu` | `cyber_neon_filter_kernel` | Convolución no lineal + color | `kernelSize` 10 · [2, 30] (desplazamiento RGB) → `int shift_px` · `intensity` 1.0 · [0.2, 3.0] (brillo neón) | Karen |
| `UPS_IDENTITY` | `ups_identity_kernel.cu` | `ups_identity_filter_kernel` | Semitono (geométrica + color) + composición | `kernelSize` 10 · [6, 24] (celda) · `intensity` 0.85 · [0, 1] (opacidad de la placa con el logo) + asset `ups_logo` | Andrés |
| `EXTRA_2` | `pixel_art_kernel.cu` | `pixel_art_filter_kernel` | Reducción + cuantización de color | `kernelSize` 80 · {32, 48, 64, 80, 96, 128, 160} (bloques en el lado largo) → `int cells_long_side` | Andrés |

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

- Lanzamiento 2D: `block = (16,16,1)`, `grid = (ceil(w/16), ceil(h/16), 1)`; un hilo por píxel. Un filtro puede definir `grid_for(params, w, h)` (EXTRA_2: un bloque por celda).
- Cada kernel debe proteger el acceso con `if (x >= width || y >= height) return;`.
- `totalThreads = grid.x·grid.y·grid.z · block.x·block.y·block.z` (incluye los hilos del guard).
- Para conectar un kernel solo se edita su `.cu` y su entrada en `FILTER_REGISTRY`.
  No hace falta tocar `routes.py` ni `ImageProcessorUseCase`.
- `services/ms-gpu-pycuda/tests/test_filter_registry.py` verifica que la firma de
  cada `.cu` coincide con lo declarado en el registro (se ejecuta sin GPU:
  `python -m unittest discover -s tests` desde `services/ms-gpu-pycuda`).

## Descripción de cada filtro

1. **`MEDIA`** (implementado, color RGB): suavizado por promedio aritmético por canal en una ventana $(2r+1)\times(2r+1)$ con $r = \lfloor\text{kernelSize}/2\rfloor$, bordes *clamp-to-edge*, acumulación `float32` y salida redondeada (`__float2int_rn`) y saturada a $[0, 255]$. Resultado conocido: cualquier imagen uniforme $(R, G, B)$ permanece exacta.
2. **`NITIDEZ`** (implementado, color RGB): realce de altas frecuencias por canal con máscara 3×3 parametrizada por `intensity` ($\alpha$): centro $1 + 4\alpha$, vecinos ortogonales $-\alpha$ (suma de pesos $= 1$, preserva el brillo en zonas uniformes). Bordes *clamp-to-edge*, `float32`, saturación $[0, 255]$.
3. **`LAPLACIANO`** (implementado, color RGB): operador diferencial 3×3 8-conectado ($8\cdot I_c - \sum_{i=1}^{8} I_i$) por canal tomando $\text{intensity}\cdot| \nabla^2 I |$ con `fabsf` para conservar contornos cromáticos. Bordes *clamp-to-edge*, `float32`, saturación $[0, 255]$. Resultado conocido: imagen uniforme $\rightarrow 0$ en todos los píxeles.
4. **`UPS_IDENTITY`**, Semitono UPS (implementado). Efecto institucional obligatorio: transformación geométrica y de color, más composición. **No es una convolución.**
   - **Semitono (un hilo por píxel):**
     - Se rota la grilla 45°: $u = (x+y)/\sqrt2$, $v = (y-x)/\sqrt2$, con celdas de $S$ = `kernelSize` px.
     - En el centro de cada celda se mide la luminancia media 3×3, $Y = 0.299R + 0.587G + 0.114B$, y la oscuridad $k = 1 - Y/255$.
     - Radio del punto: $r = 0.59\,S\,\sqrt{k}$, de modo que el área del punto es proporcional a la oscuridad.
     - Cobertura con antialiasing: $\mathrm{cov} = \mathrm{clamp}(r + 0.5 - d, 0, 1)\cdot\min(1, 2r)$.
     - Color: $\text{papel} + \mathrm{cov}\cdot(\text{tinta} - \text{papel})$, con tinta = Azul UPS `#002855` y papel = 28 % Dorado UPS `#F2A900` + 72 % blanco.
   - **Placa institucional con el logo** (esquina inferior derecha):
     - La caja del logo mide el 30 % del ancho, con el alto según la proporción del logo. La placa agrega un margen interno del 6 % y queda a un margen exterior del 3 % del lado menor.
     - Composición: placa $= \text{papel} + (A/255)\,(\text{logo} - \text{papel})$, con el logo RGBA muestreado de forma **bilineal en la GPU**. Luego salida $= c + \text{intensity}\cdot(\text{placa} - c)$.
     - La placa de papel hace que el logo azul contraste con los puntos azules. Fuera de la placa la salida no cambia.
   - **Bordes:** clamp-to-edge al muestrear el centro de las celdas del borde.
   - **Tipos:** float32 en coordenadas y mezcla; la salida se satura y se redondea.
   - **Resultados conocidos:**
     - Imagen blanca con opacidad 0: todo papel, $(251, 231, 184)$.
     - Imagen negra: más del 75 % de los píxeles son tinta exacta, $(0, 40, 85)$.
     - Con un logo rojo opaco y opacidad 0.5: solo cambia la placa calculada, y lo hace según la regla de mezcla (±1).
5. **`EXTRA_1`**, Neón Cyber / glitch RGB (implementado). Combina tres efectos en un solo kernel, un hilo por píxel:
   - **Aberración cromática:** el canal R se toma desplazado `shift_px` píxeles a la derecha y el B a la izquierda (*clamp-to-edge*); G no se desplaza. Los canales base se atenúan ($0.72\,R$, $0.56\,G$, $0.88\,B$) para el tono *synthwave*, y una de cada 4 filas se oscurece al 88 % (scanlines).
   - **Contornos con Sobel 2D** sobre la luminancia $Y = 0.299R + 0.587G + 0.114B$: $G = \sqrt{G_x^2 + G_y^2}$ y $\text{edge} = \min(G/255,\ 1.5)\cdot\text{intensity}$. Esta es la parte **no lineal**.
   - **Color del neón:** mezcla entre cian $(0, 245, 255)$ y magenta $(255, 40, 210)$ con $t = 0.5 + 0.5\sin(\operatorname{atan2}(G_y, G_x) + 0.01\,x)$, así el color depende de la orientación del borde.
   - **Salida:** $\text{base} + \text{edge}\cdot\text{neón}$ por canal, `float32`, redondeo y saturación $[0, 255]$.
   - **Validación:** `test_cyber_neon_matches_reference` compara con una referencia NumPy para varios `shift_px` e `intensity`.
   - `sobel_kernel.cu` (`sobel_gradient_filter_kernel`, magnitud de Sobel por canal) fue la primera versión de EXTRA_1. Sigue en el repositorio, pero **no está registrado** en `FILTER_REGISTRY`.
6. **`EXTRA_2`**, Pixel Art / mosaico (implementado). Reducción por bloque más cuantización de color. **No es una convolución.**
   - **Tamaño de celda relativo a la imagen:** $S = \lceil \max(W,H) / N \rceil$, con $N$ = `kernelSize` = número de bloques en el lado largo. Por ejemplo, una foto de 4000×3000 con $N = 80$ (el valor por defecto) da celdas de 50 px y 80×60 bloques. Así el efecto se ve igual en cualquier resolución.
   - **Distribución del trabajo:**
     - Un bloque CUDA de 16×16 = 256 hilos por celda, con grid = (⌈W/S⌉, ⌈H/S⌉, 1).
     - Como $S$ puede superar 16, cada hilo recorre la celda con paso 16 en x e y. Los hilos de un warp leen píxeles consecutivos, así que el acceso es coalescido. Cada hilo acumula una suma parcial en registros.
   - **Reducción en memoria compartida:**
     - Las 256 sumas parciales van a `__shared__`.
     - Una reducción en árbol de 8 pasos con `__syncthreads()` obtiene la suma de la celda.
     - Cada píxel se lee y se escribe una sola vez.
   - **Cuantización a 16 niveles por canal** (4096 colores, la "paleta de 12 bits" de las computadoras retro). Conserva los tonos con el escalonado del pixel art. En aritmética entera exacta:

     $\text{nivel} = \lfloor(30\,\Sigma + 255\,n)/(510\,n)\rfloor$ y salida $= 17\cdot\text{nivel} \in \{0, 17, …, 255\}$. Las sumas son `long long`.
   - **Bordes:** las celdas incompletas del borde promedian solo sus $n$ píxeles reales.
   - **Resultado conocido:** una imagen uniforme de valor 100 da 102.
   - **Validación:** igualdad **exacta** con una referencia NumPy en 6 casos: 1×1, 17×33, 64×50, 300×257, 1280×720 (celdas de 40 px, mayores que el bloque) y 333×1000. Ver `tests/test_gpu_kernels.py`.
