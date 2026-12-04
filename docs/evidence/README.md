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

## 3. Plan de carga, estrés y recuperación (k6)

El plan completo se ejecuta con un solo comando. Metodología, fases, condiciones de finalización y verificaciones en [load-tests/README.md](../../load-tests/README.md):

```bash
python load-tests/test_users.py create ~/k6_users.json
bash load-tests/run_plan.sh ~/k6_users.json docs/evidence/load/$(date +%F)_plan
python load-tests/test_users.py delete ~/k6_users.json
```

El resultado de la última ejecución, con su interpretación, está en [load/2026-12-04_plan/README.md](load/2026-12-04_plan/README.md).

### Qué debe mostrar cada evidencia

| Requisito del enunciado | Evidencia | Dónde se ve |
|---|---|---|
| Ejecución real en GPU, sin CPU fallback | `gpu/…_gpu-health.json`; `load/…_plan/run*/ms-gpu-pycuda.log` | `deviceName`, 6 filtros `READY`; `GPU_COMPLETED request_id=… kernel_ms=…` por solicitud |
| 6 kernels propios correctos y efecto UPS | `tests/…_ms-gpu-pycuda_docker.txt`; `load/…_plan/funcional/` | Kernels contra NumPy, región y regla de mezcla UPS; los 6 filtros por la API (42/42) |
| Entradas inválidas y recuperación | `load/…_plan/funcional/k6_stdout_funcional.txt` | 400 con código claro y luego una solicitud válida con resultado idéntico a la referencia |
| Aislamiento entre usuarios | `load/…_plan/funcional/` y `analisis/jobs_run*.csv` | 8 solicitudes simultáneas de A y B; bajo carga, cada resultado tiene el SHA-256 de su usuario |
| Métricas por solicitud persistidas y contrastadas | `analisis/resultados.md` (correlación) | Mismo `kernel_ms` en la API, el log GPU y `gpu_metrics`, unidos por `job_id` |
| Carga (3 niveles), estrés y recuperación | `analisis/resultados.md`, `analisis/*.png` | Mediana, p95, exitosas/s, errores y rechazos por fase |
| Cola acotada y rechazo controlado | `load/…_plan/rafaga_capacidad_1/` | `429 GPU_QUEUE_FULL` con `Retry-After`, sin resultados incorrectos |
| Cuellos de botella | `analisis/desglose_por_etapa.png`, `run1_nvidia-smi-dmon.txt` | Kernel ≈ 0,2 ms frente a ≈ 4 s del total; SM ≈ 1 % |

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
| 2026-12-04 | Stack completo + k6 (validación funcional) | [load/2026-12-04_plan/funcional/](load/2026-12-04_plan/funcional/k6_stdout_funcional.txt) | 42/42 checks: 6 filtros, inválidos, recuperación, historial, aislamiento |
| 2026-12-04 | Stack completo + k6 (corrida 1) | [load/2026-12-04_plan/run1/](load/2026-12-04_plan/run1/) | 3 niveles + estrés hasta 32 VU + recuperación; límite observado con 32 VU (5,2 % de fallos en Storage) |
| 2026-12-04 | Stack completo + k6 (corrida 2) | [load/2026-12-04_plan/run2/](load/2026-12-04_plan/run2/) | Repetición de los 3 niveles: consistente con la corrida 1 |
| 2026-12-04 | GPU con capacidad 1 + 0 | [load/2026-12-04_plan/rafaga_capacidad_1/](load/2026-12-04_plan/rafaga_capacidad_1/k6_stdout_rafaga.txt) | 8 completadas · 32 × 429 · 0 incorrectas |
| 2026-12-04 | Análisis | [load/2026-12-04_plan/README.md](load/2026-12-04_plan/README.md), [resultados.md](load/2026-12-04_plan/analisis/resultados.md) | 1 279 procesamientos verificados; kernel < 0,01 % del tiempo completo |
| _pendiente_ | App móvil | `screenshots/` | Capturas de la app y de `nvidia-smi` |
