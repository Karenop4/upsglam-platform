<!--
Capa: Application / Infrastructure Documentation
Responsabilidad: Explicar el backend integrador ms-processing (Spring WebFlux):
  flujo de una solicitud, concurrencia no bloqueante, integración con
  ms-gpu-pycuda y Supabase, tratamiento de esperas, fallos y archivos.
Regla de Dependencia: Referencia de services/ms-processing.
-->
# ms-processing: backend integrador de procesamiento

Microservicio Spring Boot 4 con WebFlux y arquitectura hexagonal. Coordina la app móvil (a través del API Gateway), el servicio PyCUDA y Supabase (PostgREST y Storage).

| Capa | Contenido |
|---|---|
| `domain` | `ProcessingJob`, `GpuMetrics`, `ProcessingErrorCode`, `ImageFormat` (magic bytes) y puertos `in`/`out` |
| `application` | `ProcessImageUseCaseImpl` (orquestador) y `FilterParameterValidator` |
| `infrastructure` | Controladores, `AuthContextWebFilter`, adaptadores WebClient (`PyCudaWebClientAdapter`, `JobPostgrestAdapter`, `SupabaseStorageAdapter`) y configuración |

## Flujo de `POST /api/v1/processing/jobs`

```
App ──JWT──▶ Gateway (valida JWT, inyecta X-User-Id) ──▶ ms-processing
  1. leer multipart (máx. GPU_MAX_FILE_SIZE_MB; más grande → 413 sin cargarlo entero)
  2. validar magic bytes, filtro y parámetros contra el catálogo GPU (en caché 5 min) → 400 sin crear job
  3. INSERT processing_requests (QUEUED, parámetros enviados)            [service_role]
  4. Mono.zip(                                                            ── en paralelo ──
       a) subir original → upsglam-originals/{userId}/{jobId}.{ext}      [Storage privado]
       b) PATCH PROCESSING → POST ms-gpu-pycuda/internal/gpu/process      [X-Request-Id = jobId]
     )
  5. GET /internal/gpu/results/{jobId} → subir upsglam-images/{userId}/processed/{jobId}.png
  6. INSERT gpu_metrics + PATCH COMPLETED (parámetros efectivos)         [service_role]
  7. DELETE /internal/gpu/results/{jobId} (best effort, no se espera)
  8. Respuesta 200: job COMPLETED con métricas, URL pública del resultado y URL firmada del original
```

Si algo falla desde el paso 3, se hace `PATCH FAILED` con `error_code` y `error_message`, y se responde con el `jobId`. Las métricas GPU solo se guardan cuando la GPU las midió de verdad.

## Concurrencia y no bloqueo

- **Sin hilos bloqueados:** todas las llamadas salientes (GPU, PostgREST, Storage) usan `WebClient` sobre Reactor Netty. No hay JDBC ni `block()`. Mientras se espera a la GPU, el event loop atiende otras solicitudes.
- **Etapas independientes en paralelo:** la subida del original y la llamada a la GPU no dependen entre sí, así que se combinan con `Mono.zip`. La latencia de esa etapa es el máximo de las dos, no la suma.
- **Lectura del multipart:** `DefaultPartHttpMessageReader` limita las partes, guarda en memoria hasta 256 KB (lo demás va a disco temporal) y corta un archivo que excede el máximo.
- **Esperas acotadas:**

  | Destino | Conexión | Respuesta |
  |---|---|---|
  | ms-gpu-pycuda | 3 s | 40 s (`GPU_RESPONSE_TIMEOUT`) |
  | Supabase | 3 s | 15 s |

  Todo queda por debajo del timeout del Gateway (60 s). La cola de la GPU tiene su propio límite de 15 s (`GPU_QUEUE_TIMEOUT`).
- **Capacidad:** ms-processing no encola. La política de capacidad vive en ms-gpu-pycuda (semáforo y cola acotada): cuando la cola se llena, ms-processing recibe 429, marca el job `FAILED (GPU_QUEUE_FULL)` y responde 429 con `Retry-After`.
- **Catálogo en caché:** `Mono.cache` con TTL evita consultar `/internal/gpu/filters` en cada solicitud. Los errores no se cachean.

## Errores

| Situación | Código | HTTP | ¿Job creado? |
|---|---|---|---|
| No es JPEG/PNG/WEBP | `INVALID_IMAGE` | 400 | No |
| Archivo mayor al límite | `IMAGE_TOO_LARGE_BYTES` | 413 | No |
| Filtro o parámetro inválido | `UNKNOWN_FILTER` / `INVALID_PARAMETERS` | 400 | No |
| GPU no disponible al consultar el catálogo | `GPU_UNAVAILABLE` | 503 | No |
| Cola GPU llena | `GPU_QUEUE_FULL` | 429 + `Retry-After` | Sí, `FAILED` |
| Espera en cola agotada | `GPU_QUEUE_TIMEOUT` | 503 | Sí, `FAILED` |
| La GPU no responde a tiempo | `GPU_TIMEOUT` | 504 | Sí, `FAILED` |
| Error CUDA | `GPU_PROCESSING_FAILED` | 502 | Sí, `FAILED` (con métricas si las hubo) |
| Error de Storage o de PostgREST | `STORAGE_ERROR` / `PERSISTENCE_ERROR` | 502 | Sí `FAILED`, o no si falló el `INSERT` |
| Reinicio con jobs en curso | `INTERRUPTED` | — | Al arrancar se marcan `FAILED` (`OrphanJobRecoveryListener`) |

## Seguridad y permisos

- **Identidad:** `AuthContextWebFilter` exige `X-User-Id` (UUID), que lo inyecta el Gateway tras validar el JWT, y `Authorization: Bearer`. Este servicio no es accesible desde fuera de la red de Docker.
- **Escrituras** (`processing_requests`, `gpu_metrics`, Storage): con `service_role`. La migración 003 quita a los usuarios el permiso de crear o modificar solicitudes.
- **Lecturas** (historial y job): con el JWT del usuario, propagado en el Reactor Context. Se aplican las políticas RLS y además el filtro explícito `user_id`.
- **Rutas de Storage:** las arma el servidor con UUIDs, nunca con nombres enviados por el cliente. Las originales van a un bucket privado y se exponen solo con URLs firmadas de `SIGNED_URL_TTL_SECONDS` de duración, que se regeneran en cada consulta.

## Archivos temporales y resultados fallidos

- **ms-processing:** no escribe imágenes en disco propio, salvo el archivo temporal del multipart, que Spring borra al terminar la solicitud.
- **ms-gpu-pycuda:** guarda el resultado en memoria con TTL (`GPU_TEMP_RESULT_TTL_SECONDS`). ms-processing lo borra apenas lo sube a Storage; si no, expira solo.
- **Job fallido:** puede quedar con su original en el bucket privado como evidencia del intento. Nunca tiene `processed_image_url`, y su historial muestra `FAILED` con `error_code`.

## Observabilidad para las pruebas de carga

Cada solicitud deja líneas con su `job_id`, el mismo valor que `X-Request-Id` en los logs de ms-gpu-pycuda:

```
JOB_SUBMITTED job_id=… user_id=… filter=EXTRA_2 bytes=… format=PNG
JOB_COMPLETED job_id=… total_ms=… insert_ms=… upload+gpu_ms=… result_ms=… persist_ms=… gpu_kernel_ms=… gpu_queue_ms=… grid=… block=… threads=…
JOB_FAILED    job_id=… error_code=GPU_QUEUE_FULL total_ms=…
```

Con esas líneas se puede separar el tiempo de cálculo (`gpu_kernel_ms`), la espera en cola (`gpu_queue_ms`) y el resto del sistema (Supabase y red) en el análisis de cuellos de botella.
