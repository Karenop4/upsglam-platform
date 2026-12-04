# Pruebas de carga y concurrencia GPU (k6)

[`gpu_concurrency_test.js`](gpu_concurrency_test.js) envía imágenes reales a
`POST /api/v1/processing/jobs` a través del API Gateway. Recorre todo el flujo:
Gateway → ms-processing → Supabase (Storage y PostgREST) → ms-gpu-pycuda (CUDA).

## Escenarios

| `SCENARIO` | Qué hace | Qué demuestra |
|---|---|---|
| `smoke` | 1 VU procesa los 6 filtros, uno con parámetros explícitos. Luego consulta cada job con `GET /jobs/{id}` y prueba un 400, un filtro desconocido y una llamada sin token. | Los 6 kernels responden con métricas GPU reales. Cada respuesta corresponde a su usuario y filtro. Otro usuario recibe 404. |
| `burst` | `BURST_VUS` solicitudes simultáneas (por defecto el doble de `GPU_CAPACITY` = 40). | Que una ráfaga no produce 5xx: lo que la GPU no puede encolar recibe **429 `GPU_QUEUE_FULL`** con `Retry-After`, sin métricas inventadas. Con la capacidad por defecto no llega a haber 429 (ver [Forzar el rechazo 429](#forzar-el-rechazo-429)). |
| `sustained` | `SUSTAINED_RATE` jobs/s (por defecto 4) durante `SUSTAINED_DURATION` (60 s). | Latencias p95 y reparto entre tiempo de kernel, espera en cola y el resto del sistema. |
| `all` (por defecto) | Los tres en secuencia: smoke en 0 s, burst en 1 min, sustained en 2 min. | |

La imagen por defecto es [`fixtures/sample_1280x720.jpg`](fixtures/sample_1280x720.jpg), una imagen sintética de 70 KB.
Para usar otra, pase `-e IMAGE_PATH=...` (JPEG o PNG, máx. 10 MB).

## Requisitos

1. Stack levantado: `docker compose up -d --build`, con todos los servicios `healthy`.
2. [k6](https://grafana.com/docs/k6/latest/set-up/install-k6/) instalado. En Windows: `winget install k6 --source winget`.
3. Un usuario de prueba en Supabase Auth. Opcionalmente, un segundo usuario para la prueba de aislamiento.

## Ejecución

Desde la carpeta `load-tests/`:

```bash
cd load-tests

# Opción A: iniciar sesión en setup() con email/contraseña
k6 run \
  -e SUPABASE_URL="$SUPABASE_URL" -e SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY" \
  -e TEST_EMAIL=tester@ups.edu.ec -e TEST_PASSWORD='***' \
  -e TEST_EMAIL_B=tester2@ups.edu.ec -e TEST_PASSWORD_B='***' \
  gpu_concurrency_test.js

# Opción B: usar un access token ya emitido (expira en ~1 h)
k6 run -e TOKEN="eyJ..." -e SCENARIO=burst gpu_concurrency_test.js
```

En PowerShell, cargue antes las variables de `.env` o escríbalas a mano en cada `-e`.

### Variables

| Variable | Default | Uso |
|---|---|---|
| `API_BASE_URL` | `http://localhost:8080/api/v1` | URL del Gateway. |
| `SCENARIO` | `all` | `smoke`, `burst`, `sustained` o `all`. |
| `TOKEN` / `TOKEN_B` | — | Access tokens de Supabase (usuario A y B). |
| `TEST_EMAIL`, `TEST_PASSWORD` (`_B`) | — | Alternativa a `TOKEN`: requiere `SUPABASE_URL` y `SUPABASE_ANON_KEY`. |
| `GPU_CAPACITY` | `20` | `GPU_MAX_CONCURRENT_TASKS + GPU_QUEUE_MAX_SIZE`. Cámbielo si cambia esos valores en `.env`. |
| `BURST_VUS` | `2 × GPU_CAPACITY` | Solicitudes simultáneas del burst. |
| `SUSTAINED_RATE`, `SUSTAINED_DURATION` | `4`, `60s` | Llegadas por segundo y duración del escenario sostenido. |
| `FILTER` | rota los 6 | Fija un único filtro para burst y sustained. |
| `IMAGE_PATH` | `./fixtures/sample_1280x720.jpg` | Imagen a enviar. |
| `SUMMARY_PATH` | `results/summary.json` | Resumen JSON completo para las evidencias. |

## Métricas y umbrales

| Métrica | Significado |
|---|---|
| `jobs_completed` | Respuestas 200 `COMPLETED`, etiquetadas por filtro. |
| `jobs_rejected_queue_full` | 429 `GPU_QUEUE_FULL` (rechazo controlado). |
| `jobs_queue_timeout` | 503 `GPU_QUEUE_TIMEOUT`: esperó más de `GPU_TASK_TIMEOUT_SECONDS` en cola. |
| `jobs_unexpected` | Cualquier otra respuesta. **Umbral: 0.** |
| `job_contract_ok` | Fracción de respuestas 200/429 que cumplen el contrato. **Umbral: 100 %.** |
| `gpu_kernel_ms`, `gpu_queue_wait_ms`, `gpu_transfer_ms` | Tiempos que reporta la GPU (eventos CUDA y `ConcurrencyManager`). |
| `job_total_ms` | Tiempo de extremo a extremo medido por ms-processing. |

Umbrales adicionales: todos los checks del smoke deben pasar, y el p95 de las respuestas 200 del escenario sostenido debe quedar por debajo de 15 s.
Un 429 cuenta como respuesta esperada, no como `http_req_failed`.

### Qué esperar en el burst

Con los valores por defecto (4 permisos + 16 en cola), una ráfaga de 40 se completa
entera: en la medición del 2026-12-04 hubo 40/40 `COMPLETED` y la espera máxima en cola fue de 125 ms.
Un permiso se ocupa solo durante el kernel y sus transferencias (≈ 1–15 ms con
1280×720). Además, las subidas a Supabase en ms-processing escalonan la llegada de
las solicitudes a la GPU, así que la cola no llega a llenarse. El cuello de botella
es la E/S con Supabase, no la GPU (ver [docs/evidence/README.md](../docs/evidence/README.md#resultados-2026-12-04)).

### Forzar el rechazo 429

Para demostrar la cola acotada, reinicie solo el servicio GPU con capacidad mínima.
Las variables de shell tienen prioridad sobre `.env`, así que no hace falta editarlo:

```bash
GPU_MAX_CONCURRENT_TASKS=1 GPU_QUEUE_MAX_SIZE=0 docker compose up -d --no-deps ms-gpu-pycuda
k6 run -e SCENARIO=burst -e GPU_CAPACITY=1 -e BURST_VUS=40 -e TOKEN=... gpu_concurrency_test.js
docker compose up -d --no-deps --force-recreate ms-gpu-pycuda   # restaurar 4 + 16
```

Resultado esperado: una parte `COMPLETED` y el resto `429 GPU_QUEUE_FULL` con
`Retry-After`, `jobs_unexpected = 0`. En la medición: 12 completados y 28 rechazados.

> Antes de este hallazgo, la ráfaga recibía `503` del Gateway: el bulkhead por
> defecto de Spring Cloud CircuitBreaker (25 llamadas) rechazaba el exceso y abría
> el circuit breaker. Ahora está desactivado (ver [api-gateway.md](../docs/architecture/api-gateway.md)).

## Correlación con los logs

Cada job tiene un `jobId`, que es el mismo `X-Request-Id` que aparece en ms-gpu-pycuda:

```bash
docker compose logs ms-processing | grep -E "JOB_(COMPLETED|FAILED)"
docker compose logs ms-gpu-pycuda | grep <jobId>
```

Ver [docs/architecture/ms-processing.md](../docs/architecture/ms-processing.md#observabilidad-para-las-pruebas-de-carga)
y [docs/architecture/concurrency-policy.md](../docs/architecture/concurrency-policy.md).
Para guardar los resultados como evidencia de la defensa, siga [docs/evidence/README.md](../docs/evidence/README.md).
