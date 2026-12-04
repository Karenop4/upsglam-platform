<!--
Capa: Application / Architecture Documentation
Responsabilidad: Documentar la política explícita de concurrencia, cola acotada,
  rechazo controlado HTTP 429 y recuperación de trabajos PROCESSING huérfanos.
Regla de Dependencia: Especifica el comportamiento de ConcurrencyManager en
  ms-gpu-pycuda y OrphanJobRecoveryListener / QueuePolicy en ms-processing.
-->
# Política de Concurrencia y Recuperación de Fallos

## 1. Control de concurrencia en la GPU (`ms-gpu-pycuda`)

| Variable | Default | Efecto |
|---|---|---|
| `GPU_MAX_CONCURRENT_TASKS` | 4 | Solicitudes que pueden usar la GPU a la vez (permisos) |
| `GPU_QUEUE_MAX_SIZE` | 16 | Solicitudes que pueden esperar un permiso (cola FIFO) |
| `GPU_TASK_TIMEOUT_SECONDS` | 15 | Espera máxima en cola |

Flujo de una solicitud en `ImageProcessorUseCase`:

1. **Validación sin GPU:** filtro y parámetros, tamaño, magic bytes y dimensiones. Un error aquí devuelve 400/413 sin consumir permiso.
2. **Permiso (`ConcurrencyManager`):**
   - Si hay permiso libre y nadie esperando, la solicitud entra de inmediato (`queueWaitMs = 0`).
   - Si no, entra a la cola FIFO. Si la cola ya tiene `GPU_QUEUE_MAX_SIZE` solicitudes, se responde **`429 GPU_QUEUE_FULL`** de inmediato, con `Retry-After`.
   - Esta es la **única** limitación de concurrencia del sistema: el API Gateway no tiene bulkhead (ver [api-gateway.md](api-gateway.md)), así que el 429 llega intacto al cliente en vez de convertirse en un 503 del Gateway.
   - Si espera más de `GPU_TASK_TIMEOUT_SECONDS`, se responde **`503 GPU_QUEUE_TIMEOUT`**.
   - El tiempo real de espera se reporta como `gpuMetrics.queueWaitMs`.
3. **Ejecución:** un pool de `GPU_MAX_CONCURRENT_TASKS` hilos. Cada solicitud usa su **propio stream CUDA**, sus propios buffers (host pinned y VRAM) y libera todo al terminar, también si falla.
4. **Resultado:** PNG en `TempResultStore`, con clave `requestId` y TTL.

### Comportamiento real (qué significa "concurrente")

- **HTTP:** el servicio corre en un único proceso uvicorn y un event loop. Atiende muchas conexiones a la vez porque la decodificación y la GPU corren en hilos aparte.
- **Kernels:** se permiten hasta 4 solicitudes simultáneas en la GPU, cada una en su stream. Eso **no garantiza** que 4 kernels se ejecuten a la vez: un kernel de una imagen grande ocupa todos los SM, y el planificador del hardware los superpone solo si sobran recursos. Lo que sí se superpone son las copias H2D/D2H de una solicitud con el kernel de otra (motor de copia independiente).
- **Medición de referencia** (RTX 3050 Laptop, 1024×1024, 300 ejecuciones, medianas): el kernel tarda ~0,36 ms en EXTRA_2 (Pixel art, N = 32) y ~0,22 ms en UPS_IDENTITY, mientras que las transferencias H2D + D2H tardan ~0,63–0,72 ms. El cálculo es una fracción pequeña del tiempo total; a mayor carga dominan la espera en cola, la codificación PNG y la red.
- **Medición de extremo a extremo** (plan k6 del 2026-12-04, 1 279 trabajos de 1280×720 verificados): el procesamiento completo tiene una mediana de ≈ 4 s, de los cuales el kernel es ≈ 0,2 ms (< 0,01 %). Con hasta **32 usuarios simultáneos**, la espera en la cola GPU fue **0 ms** y los SM trabajaron al ~1 %: la cola nunca se llenó y el límite apareció antes en Supabase Storage. Ver [docs/evidence/load/2026-12-04_plan/](../evidence/load/2026-12-04_plan/README.md).
- **Aislamiento:** ningún buffer se comparte entre solicitudes. El único estado compartido es de solo lectura: módulos compilados y el logo UPS en VRAM. `tests/test_gpu_kernels.py` envía 12 imágenes distintas a la vez y verifica que cada `requestId` recibe su propio resultado, idéntico a la referencia.

### Errores CUDA y recuperación

- **Falta de GPU, driver o PyCUDA:** `/health` responde 503 con el diagnóstico y `/process` responde `503 GPU_UNAVAILABLE`. **Nunca se procesa en CPU.**
- **Kernel que no compila:** solo ese filtro queda no disponible (se ve en `/health/gpu → filters`); los demás siguen operando.
- **Error CUDA "recuperable"** (por ejemplo, falta de VRAM): `500 GPU_PROCESSING_FAILED`. Se libera la memoria y la siguiente solicitud se atiende con normalidad.
- **Error CUDA "sticky"** (acceso ilegal a memoria): deja el contexto inutilizable. El servicio lo detecta y `/health` pasa a 503 para que el contenedor se reinicie. Los guards de límites de todos los kernels previenen este caso.
- **Garantía de permisos:** el permiso se libera siempre (`async with`), aunque el kernel falle o el cliente cancele. Los tests cubren timeout y cancelación sin fuga de permisos.

## 2. Recuperación de `PROCESSING` huérfanos (`ms-processing`)

Al iniciar `ms-processing`, el componente `OrphanJobRecoveryListener` consulta en Supabase (`processing_requests`) los registros que quedaron en `PROCESSING` o `QUEUED` por un reinicio inesperado. Los marca como `FAILED` (`error_code = INTERRUPTED`), sin inventar métricas GPU.
