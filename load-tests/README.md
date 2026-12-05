# Plan automatizado de validación, carga, estrés y recuperación (k6)

El plan usa **la misma API que la app móvil**: pasa por el API Gateway con usuarios reales de Supabase Auth y genera solicitudes reales de procesamiento con PyCUDA.
Mide el **procesamiento completo**: `POST /api/v1/processing/jobs` + la **descarga de la imagen final** desde Supabase Storage.
El POST es síncrono, así que responde cuando la imagen ya está procesada, guardada y persistida.
En cada solicitud se verifica automáticamente la correspondencia solicitud / usuario / resultado.

| Archivo | Qué es |
|---|---|
| [`gpu_concurrency_test.js`](gpu_concurrency_test.js) | Script k6: escenarios, verificaciones, condiciones de finalización y registro por solicitud. |
| [`run_plan.sh`](run_plan.sh) | Ejecuta todo el plan en orden y guarda las evidencias. |
| [`analyze_results.py`](analyze_results.py) | Une k6, logs y base de datos; genera tablas CSV/Markdown y gráficas. |
| [`test_users.py`](test_users.py) | Crea, exporta y elimina los 2 usuarios de prueba y sus datos en Supabase. |
| [`fixtures/`](fixtures/) | Datos de prueba: imágenes A y B de 1280×720, un archivo no válido y una imagen de 4097×8. |

## Escenario representativo

| Parámetro | Valor | Justificación |
|---|---|---|
| Filtro | `UPS_IDENTITY`, parámetros por defecto (`kernelSize` 10, `intensity` 0.85) | Es el efecto institucional y el más completo: semitono, composición y lectura del logo en la GPU. |
| Imagen | JPEG de 1280×720 (`sample_a` ≈ 70 KB para el usuario A, `sample_b` ≈ 94 KB para el B) | 1280×720 es lo que produce la cámara de la app (`ResolutionPreset.high`). Son imágenes distintas por usuario para comprobar el aislamiento. |
| Resultado | PNG de 1280×720 (≈ 750 KB) | El resultado se descarga y se compara por SHA-256 con la referencia. |
| Usuarios | 2 cuentas de Supabase: los VU impares usan la A y los pares la B | Cada respuesta debe tener el `userId` y la imagen de su usuario. |

Los 6 filtros y el efecto UPS se verifican aparte, en la validación funcional. El plan de carga usa un único escenario fijo para aislar el efecto de la carga.

## Fases

| Fase | Ejecutor k6 | Usuarios simultáneos | Duración | Para qué |
|---|---|---|---|---|
| `funcional` | 1 VU | 1 (más 8 simultáneas en la prueba de aislamiento) | ~1 min | Validación funcional; genera la **referencia** |
| `calentamiento` | constant-vus | 2 | 30 s | Calentar JVM, conexiones y caché CUDA. **Se excluye de las mediciones** |
| `carga_1` | constant-vus | 2 | 60 s | Nivel 1 de carga |
| `carga_2` | constant-vus | 4 | 60 s | Nivel 2 |
| `carga_3` | constant-vus | 8 | 60 s | Nivel 3 |
| `estres` | ramping-vus | 8 → 12 → 16 → 24 → 32 | rampas de 15 s + mesetas de 30 s | Subir hasta la degradación o el límite |
| `recuperacion` | constant-vus | 2 | 60 s, tras 15 s sin carga | Comparar con `carga_1` |

Es un modelo cerrado: cada usuario envía la siguiente solicitud apenas termina la anterior, sin pausa. Entre fases hay 10 s sin carga para no mezclar las iteraciones en curso.

**Condiciones de finalización del estrés** (definidas antes de ejecutar). k6 detiene el incremento cuando se cumple cualquiera de ellas:
- p95 del procesamiento completo > 30 s.
- Más del 5 % de fallos (errores o timeouts; un `429` es un rechazo controlado, no un fallo).
- Más del 50 % de rechazos `429`.
- Alcanzar **32 usuarios simultáneos**: es el límite fijado para este entorno, porque el generador corre en el mismo equipo que el servidor y Supabase Free tiene cuota de Storage y transferencia.

**Corrida 2:** se repiten el calentamiento y los 3 niveles de carga para comprobar la consistencia.

## Qué se verifica en cada solicitud

1. HTTP 200 con `status = COMPLETED`, el `userId` del token y el filtro pedido.
2. La imagen final se descarga, es PNG y mide 1280×720.
3. Su **SHA-256 es igual al de la referencia** validada sin carga para la imagen de ese usuario. Así se detecta cualquier resultado cruzado entre usuarios o corrupto.
4. Las métricas GPU de la respuesta se guardan por `jobId` para correlacionarlas después.

Un resultado que no pasa la verificación cuenta como **fallo**, nunca como éxito, y el umbral `result_valid` exige el 100 %.
Las estadísticas de tiempo (mediana y p95) se calculan **solo con procesamientos exitosos y verificados**. Los `429` (rechazos) y los fallos se reportan por separado.

## Ejecución

Requisitos: el stack levantado (`docker compose up -d --build`), [k6](https://grafana.com/docs/k6/latest/set-up/install-k6/) y Python con `matplotlib`. Desde la raíz del repo:

```bash
# 1. Usuarios de prueba (las contraseñas quedan en un archivo FUERA del repositorio)
python load-tests/test_users.py create ~/k6_users.json

# 2. Plan completo (~20 min): funcional, corrida 1, recuperación, corrida 2 y análisis
bash load-tests/run_plan.sh ~/k6_users.json docs/evidence/load/$(date +%F)_plan

# 3. Al terminar, eliminar usuarios, historial, métricas e imágenes de prueba
python load-tests/test_users.py delete ~/k6_users.json
```

Entre corridas, `run_plan.sh` exporta las métricas de la base y luego borra las imágenes de prueba de Storage, para no agotar la cuota de Supabase Free.
También se puede ejecutar una sola fase: `k6 run -e SCENARIO=funcional|plan|recuperacion|carga|rafaga -e TOKEN=... -e TOKEN_B=... load-tests/gpu_concurrency_test.js`. Si se pasa `-e REFERENCE_FILE=...`, use una ruta **absoluta**: k6 resuelve `open()` respecto al script.

### Reproducir el análisis sin volver a ejecutar las pruebas

`analyze_results.py` solo lee archivos de la carpeta de evidencias, que debe estar dentro de `docs/evidence/load/`; no se conecta a ningún servicio. Para regenerar `analisis/` a partir de los registros guardados:

```bash
python load-tests/analyze_results.py docs/evidence/load/2026-12-04_plan
```

El resultado es determinista. Con los mismos registros, `resultados.md` y los CSV salen idénticos byte a byte a los publicados.

### Forzar el rechazo 429

Con la capacidad por defecto (4 permisos + 16 en cola) la cola no se llena, porque un permiso solo se ocupa durante el kernel y las transferencias (≈ 1 ms).
Para demostrar el rechazo controlado, reinicie solo el servicio GPU con capacidad mínima:

```bash
GPU_MAX_CONCURRENT_TASKS=1 GPU_QUEUE_MAX_SIZE=0 docker compose up -d --no-deps ms-gpu-pycuda
k6 run -e SCENARIO=rafaga -e BURST_VUS=40 -e TOKEN=... -e TOKEN_B=... load-tests/gpu_concurrency_test.js
docker compose up -d --no-deps --force-recreate ms-gpu-pycuda   # restaurar 4 + 16
```

## Evidencias que genera

```
<salida>/
├── entorno.txt                     hardware, SO, versiones, ubicación del generador
├── referencia.json                 SHA-256 de los resultados validados (A y B)
├── funcional/                      resumen k6 + registro FUNCREC por filtro + logs
├── run1/  run2/
│   ├── summary_<escenario>.json    resumen k6 exportado (sin tokens)
│   ├── k6_console_<escenario>.log  una línea JOBREC por solicitud
│   ├── ms-processing-jobs.log      JOB_SUBMITTED / COMPLETED / FAILED por job_id
│   ├── ms-gpu-pycuda.log           GPU_COMPLETED por request_id (= job_id)
│   └── db_processing_requests.csv  historial y gpu_metrics persistidos en Supabase
├── run1_nvidia-smi-dmon.txt        utilización de la GPU durante la corrida 1
└── analisis/
    ├── resultados.md               tablas por fase, estrés por nivel, HTTP frente a procesamiento completo,
    │                               correlación, consistencia, recuperación
    ├── resumen_fases_run*.csv  estres_por_nivel_run1.csv  http_vs_completo_run*.csv  jobs_run*.csv
    └── *.png                       gráficas
```

La **correlación** une cada solicitud por su `job_id` en 4 fuentes: la respuesta de la API, el log de `ms-processing`, el log de `ms-gpu-pycuda` y la fila persistida en `gpu_metrics`.
Con eso compara el `kernel_ms` de las cuatro y separa el tiempo de cálculo de las esperas y del resto del sistema.
