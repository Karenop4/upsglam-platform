<!--
Capa: Testing & Verification Evidence
Responsabilidad: Directorio de evidencias de pruebas de integración, capturas
  de nvidia-smi, tiempos de kernel CUDA y resultados de pruebas de carga.
Regla de Dependencia: Almacena artefactos verificables para la defensa técnica.
-->
# Evidencias de ejecución y defensa técnica (UPSGlam)

Este directorio guarda artefactos **reales y reproducibles** de la plataforma en
ejecución. Nada de lo que hay aquí se escribe a mano: cada archivo sale de uno de
los comandos de abajo. Use la fecha en el nombre (`AAAA-MM-DD`) y registre el
hardware en el índice del final.

## Estructura

```
docs/evidence/
├── gpu/          # nvidia-smi, /health y /health/gpu
├── tests/        # salida de las suites de pruebas
├── load/         # resúmenes k6 y logs correlacionados
└── screenshots/  # capturas de la app y de nvidia-smi bajo carga
```

## 1. Hardware y entorno GPU

```bash
mkdir -p docs/evidence/gpu
nvidia-smi > docs/evidence/gpu/$(date +%F)_nvidia-smi.txt
docker compose ps > docs/evidence/gpu/$(date +%F)_compose-ps.txt

# El servicio GPU no publica puertos: se consulta desde dentro de su red
docker compose exec ms-gpu-pycuda python -c "import urllib.request,sys; sys.stdout.write(urllib.request.urlopen('http://localhost:8000/internal/gpu/health/gpu').read().decode())" \
  > docs/evidence/gpu/$(date +%F)_gpu-health.json
```

`gpu-health.json` debe mostrar el `deviceName` y los 6 filtros compilados.

## 2. Suites de pruebas

```bash
mkdir -p docs/evidence/tests
(cd services/api-gateway   && ./mvnw -q test) 2>&1 | tee docs/evidence/tests/$(date +%F)_api-gateway.txt
(cd services/ms-social     && ./mvnw -q test) 2>&1 | tee docs/evidence/tests/$(date +%F)_ms-social.txt
(cd services/ms-processing && ./mvnw -q test) 2>&1 | tee docs/evidence/tests/$(date +%F)_ms-processing.txt

# Kernels CUDA contra referencias NumPy, dentro de la imagen CUDA real.
# La imagen de producción no incluye tests/: se montan en un contenedor temporal.
# test_routes se ejecuta en el host porque necesita httpx (dependencia solo de pruebas).
docker compose run --rm --no-deps -v "./services/ms-gpu-pycuda/tests:/workspace/tests:ro" \
  ms-gpu-pycuda python -m unittest -v tests.test_gpu_kernels tests.test_filter_registry \
  tests.test_concurrency_manager tests.test_image_io tests.test_temp_result_store 2>&1 \
  | tee docs/evidence/tests/$(date +%F)_ms-gpu-pycuda_docker.txt
```

En Git Bash para Windows, anteponga `MSYS_NO_PATHCONV=1` para que no se traduzca la ruta `/workspace/tests`.

`test_gpu_kernels.py` es la evidencia principal de corrección: compara cada kernel
con una referencia NumPy y verifica que 12 solicitudes concurrentes reciben cada
una su propio resultado.

## 3. Pruebas de carga (k6)

Ver [load-tests/README.md](../../load-tests/README.md) para las credenciales. El
resumen JSON nunca incluye los access tokens: `handleSummary` los elimina.

```bash
mkdir -p docs/evidence/load
cd load-tests
for sc in smoke burst sustained; do
  k6 run -e SCENARIO=$sc -e TOKEN=... -e TOKEN_B=...     -e SUMMARY_PATH=../docs/evidence/load/$(date +%F)_k6-$sc.json     gpu_concurrency_test.js 2>&1 | tee ../docs/evidence/load/$(date +%F)_k6-$sc.txt
done
cd ..

# Utilización de la GPU durante la carga sostenida (en otra terminal)
nvidia-smi dmon -s um -d 1 -c 75 > docs/evidence/load/$(date +%F)_nvidia-smi-dmon-sustained.txt

# Logs con job_id para separar tiempo de kernel, cola y resto del sistema
docker compose logs --no-color ms-processing | grep -E "JOB_(SUBMITTED|COMPLETED|FAILED)"   > docs/evidence/load/$(date +%F)_ms-processing-jobs.log
```

Para demostrar el rechazo `429` hay que reducir la capacidad de la GPU (ver
[load-tests/README.md](../../load-tests/README.md#forzar-el-rechazo-429)).

### Qué debe mostrar cada evidencia

| Requisito | Evidencia | Dónde se ve |
|---|---|---|
| Ejecución real en GPU, sin CPU fallback | `gpu-health.json`, `nvidia-smi` | `deviceName`, los 6 filtros `READY` |
| 6 kernels propios correctos | `ms-gpu-pycuda_docker.txt` | Tests `*_matches_reference*` en OK dentro de la imagen CUDA |
| Métricas reales por solicitud | `k6-*.txt` / `.json` | `gpu_kernel_ms`, `gpu_transfer_ms`, `gpu_queue_wait_ms` |
| Cola acotada y rechazo controlado | `k6-burst-capacity1.txt` | `jobs_rejected_queue_full > 0`, `jobs_unexpected = 0` |
| Correspondencia solicitud/usuario/resultado | `k6-smoke.txt` | Checks `GET job: …` y `GET job ajeno: 404` |
| Cuellos de botella | `ms-processing-jobs.log`, `nvidia-smi-dmon-sustained.txt` | `gpu_kernel_ms` frente a `total_ms`; `sm %` |

## Resultados (2026-12-04)

Stack completo en Docker con el Gateway, Supabase en la nube y una RTX 3050 Laptop.
Imagen de 1280×720 (JPEG de 70 KB) y capacidad GPU por defecto de 4 permisos + 16 en cola, salvo donde se indica.

| Escenario | Trabajos | Resultado | Latencia de extremo a extremo |
|---|---|---|---|
| Smoke (6 filtros + validaciones) | 7 | 89/89 checks; job ajeno → 404 | mediana 1,95 s |
| Ráfaga de 40 simultáneas | 40 | 40 `COMPLETED`, 0 inesperadas | mediana 4,5 s · p95 5,3 s |
| Ráfaga de 40 con capacidad 1 + 0 | 40 | 12 `COMPLETED`, **28 × `429 GPU_QUEUE_FULL`** con `Retry-After`, 0 inesperadas | — |
| Sostenida, 4 trabajos/s durante 60 s | 240 | 240 `COMPLETED`, 1680/1680 checks | mediana 1,94 s · p95 2,3 s |

**Dónde se va el tiempo.** Medianas de 347 trabajos completados, tomadas de `ms-processing-jobs.log`:

| Etapa | Mediana | % del total |
|---|---|---|
| `insert_ms`: crear `processing_requests` (PostgREST) | 210 ms | 10 % |
| `upload+gpu_ms`: subir la original a Storage y llamar a la GPU | 472 ms | 23 % |
| `result_ms`: descargar el PNG de la GPU y subirlo a Storage | 706 ms | 35 % |
| `persist_ms`: guardar métricas y estado `COMPLETED` | 398 ms | 20 % |
| `gpu_kernel_ms`: el kernel CUDA | **0,21 ms** | **0,01 %** |
| **`total_ms`** | **2026 ms** | 100 % |

- El cálculo en GPU es despreciable frente a la E/S con Supabase. La utilización
  de los SM en la carga sostenida fue de ~1 % (`nvidia-smi dmon`).
- Con la capacidad por defecto la cola nunca se llena (espera máxima en cola de
  125 ms en la ráfaga): un permiso se ocupa solo durante el kernel y sus
  transferencias (≈ 1–15 ms), y las subidas a Supabase escalonan la llegada de
  las solicitudes. Por eso el `429` solo aparece con capacidad reducida o con
  imágenes mucho más grandes.
- **Hallazgo corregido:** la primera ráfaga recibió 15 respuestas `503` del Gateway.
  Las causaba el bulkhead por defecto de Spring Cloud CircuitBreaker (25 llamadas),
  que además abría el circuit breaker. Se desactivó (ver
  [api-gateway.md](../architecture/api-gateway.md)) y se añadió una prueba de regresión.

## Índice de evidencias

| Fecha | Entorno | Archivo | Resultado |
|---|---|---|---|
| 2026-12-04 | RTX 3050 Laptop (CC 8.6, 4 GB) · driver 621.24 · PyCUDA 2026.1 | [gpu/2026-12-04_nvidia-smi.csv](gpu/2026-12-04_nvidia-smi.csv) | GPU detectada por PyCUDA |
| 2026-12-04 | Contenedor `ms-gpu-pycuda` (CUDA 13.4) | [gpu/2026-12-04_gpu-health.json](gpu/2026-12-04_gpu-health.json), [gpu/2026-12-04_compose-ps.txt](gpu/2026-12-04_compose-ps.txt) | `UP`, 6 filtros `READY`, 4 servicios `healthy` |
| 2026-12-04 | Contenedor `ms-gpu-pycuda` | [tests/2026-12-04_ms-gpu-pycuda_docker.txt](tests/2026-12-04_ms-gpu-pycuda_docker.txt) | 37/37 OK sin omitidos (kernels contra NumPy y aislamiento concurrente) |
| 2026-12-04 | Host Windows (fuera de Docker) | [tests/2026-12-04_ms-gpu-pycuda_host-rtx3050.txt](tests/2026-12-04_ms-gpu-pycuda_host-rtx3050.txt) | 44/44 OK (incluye `test_routes`) |
| 2026-12-04 | JDK 27 | [tests/2026-12-04_api-gateway.txt](tests/2026-12-04_api-gateway.txt) | 15/15 OK |
| 2026-12-04 | JDK 27 | [tests/2026-12-04_ms-social.txt](tests/2026-12-04_ms-social.txt) | 10/10 OK |
| 2026-12-04 | JDK 27 | [tests/2026-12-04_ms-processing.txt](tests/2026-12-04_ms-processing.txt) | 8/8 OK |
| 2026-12-04 | Stack completo + k6 | [load/2026-12-04_k6-smoke.txt](load/2026-12-04_k6-smoke.txt) | 89/89 checks |
| 2026-12-04 | Stack completo + k6 | [load/2026-12-04_k6-burst.txt](load/2026-12-04_k6-burst.txt) | 40/40 completados |
| 2026-12-04 | GPU con capacidad 1 + 0 | [load/2026-12-04_k6-burst-capacity1.txt](load/2026-12-04_k6-burst-capacity1.txt) | 12 completados · 28 × 429 |
| 2026-12-04 | Stack completo + k6 | [load/2026-12-04_k6-sustained.txt](load/2026-12-04_k6-sustained.txt) | 240/240 completados, p95 2,3 s |
| 2026-12-04 | Stack completo | [load/2026-12-04_ms-processing-jobs.log](load/2026-12-04_ms-processing-jobs.log), [load/2026-12-04_nvidia-smi-dmon-sustained.txt](load/2026-12-04_nvidia-smi-dmon-sustained.txt) | Desglose de tiempos; SM ≈ 1 % |
| _pendiente_ | App móvil | `screenshots/` | Capturas de la app y de `nvidia-smi` |
