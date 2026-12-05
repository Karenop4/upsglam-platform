# Resultados del plan de carga, estrés y recuperación
Generado por `load-tests/analyze_results.py`. **Procesamiento completo** = `POST /processing/jobs` (síncrono: responde cuando la imagen ya está procesada y guardada) + descarga de la imagen final desde Supabase Storage. Las estadísticas de tiempo son solo de procesamientos **exitosos y verificados** (usuario, PNG 1280×720 y SHA-256 igual a la referencia). Los rechazos `429` y los fallos se cuentan aparte y nunca como éxitos. Exitosas/s = exitosas ÷ ventana medida de la fase.

## Corrida 1 (carga + estrés + recuperación)

| Fase | Solicitudes | Exitosas | 429 | Fallos | % error | Ventana (s) | Exitosas/s | Mediana completo (ms) | p95 completo (ms) | Mediana POST (ms) | Mediana kernel (ms) | p95 cola GPU (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Calentamiento (2 VU) | 14 | 14 | 0 | 0 | 0.0 | 31.3 | 0.45 | 4 412 | 5 309 | 2 207 | 0.200 | 0.0 |
| Carga 1 (2 VU) | 25 | 25 | 0 | 0 | 0.0 | 60.7 | 0.41 | 4 781 | 6 128 | 2 707 | 0.195 | 0.0 |
| Carga 2 (4 VU) | 60 | 60 | 0 | 0 | 0.0 | 65.0 | 0.92 | 4 163 | 5 490 | 2 043 | 0.197 | 0.0 |
| Carga 3 (8 VU) | 124 | 124 | 0 | 0 | 0.0 | 63.9 | 1.94 | 4 067 | 4 956 | 1 924 | 0.196 | 0.0 |
| Estrés (8→32 VU) | 841 | 831 | 0 | 10 | 1.2 | 210.0 | 3.96 | 4 227 | 5 426 | 2 191 | 0.204 | 0.0 |
| Recuperación (2 VU) | 27 | 27 | 0 | 0 | 0.0 | 63.9 | 0.42 | 4 667 | 5 780 | 2 441 | 0.199 | 0.0 |

### Estrés por nivel de usuarios activos

| Usuarios activos | Solicitudes | Exitosas | 429 | Fallos | % error | Ventana (s) | Exitosas/s | Mediana completo (ms) | p95 completo (ms) | Mediana POST (ms) | Mediana kernel (ms) | p95 cola GPU (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Meseta 12 VU | 92 | 92 | 0 | 0 | 0.0 | 30.0 | 3.07 | 4 046 | 4 808 | 1 956 | 0.197 | 0.0 |
| Meseta 16 VU | 120 | 120 | 0 | 0 | 0.0 | 30.0 | 4.00 | 4 050 | 4 889 | 1 978 | 0.199 | 0.0 |
| Meseta 24 VU | 172 | 172 | 0 | 0 | 0.0 | 30.0 | 5.73 | 4 202 | 5 263 | 2 184 | 0.215 | 0.0 |
| Meseta 32 VU | 192 | 182 | 0 | 10 | 5.2 | 30.0 | 6.07 | 4 496 | 5 775 | 2 491 | 0.217 | 0.0 |

### Métricas HTTP frente al procesamiento completo (run1)

Cada tarea usa 2 peticiones HTTP: `POST /processing/jobs` y la descarga de la imagen final desde Supabase Storage (solo si el POST devolvió la URL). Las columnas HTTP cuentan **todas** las peticiones, también las de tareas fallidas o rechazadas; las de procesamiento completo solo cuentan tareas exitosas y verificadas. Una petición HTTP exitosa no equivale a un procesamiento completado.

| Fase | Tareas | Peticiones HTTP | POST: mediana / p95 (ms) | POST ≠ 200 | Descargas | Descarga: mediana / p95 (ms) | Descargas fallidas | % peticiones fallidas | Procesamientos exitosos | Completo: mediana / p95 (ms) |
|---|---|---|---|---|---|---|---|---|---|---|
| Calentamiento (2 VU) | 14 | 28 | 2 207 / 2 785 | 0 | 14 | 2 046 / 2 816 | 0 | 0.0 | 14 | 4 412 / 5 309 |
| Carga 1 (2 VU) | 25 | 50 | 2 707 / 3 398 | 0 | 25 | 2 104 / 2 938 | 0 | 0.0 | 25 | 4 781 / 6 128 |
| Carga 2 (4 VU) | 60 | 120 | 2 043 / 2 956 | 0 | 60 | 2 056 / 2 954 | 0 | 0.0 | 60 | 4 163 / 5 490 |
| Carga 3 (8 VU) | 124 | 248 | 1 924 / 2 651 | 0 | 124 | 1 982 / 2 711 | 0 | 0.0 | 124 | 4 067 / 4 956 |
| Estrés (8→32 VU) | 841 | 1681 | 2 192 / 3 038 | 1 | 840 | 1 970 / 2 870 | 9 | 0.6 | 831 | 4 227 / 5 426 |
| Recuperación (2 VU) | 27 | 54 | 2 441 / 3 352 | 0 | 27 | 2 186 / 2 814 | 0 | 0.0 | 27 | 4 667 / 5 780 |

Totales HTTP que reporta k6 para toda la ejecución. Incluyen también las peticiones de `setup` (inicio de sesión en Supabase Auth, catálogo de filtros y resultado de referencia) y del calentamiento, por eso no coinciden con la suma de las fases medidas:

| Resumen k6 | Peticiones HTTP | Peticiones/s | Mediana (ms) | p95 (ms) | Fallidas | Iteraciones (tareas) | Procesamientos exitosos |
|---|---|---|---|---|---|---|---|
| `summary_plan.json` | 2140 | 4.46 | 2 126 | 2 933 | 9 (0.42 %) | 1063 | 1054 |
| `summary_recuperacion.json` | 65 | 0.73 | 2 350 | 3 386 | 0 (0.00 %) | 27 | 27 |

### Correlación de métricas GPU (run1)

| Comprobación | Resultado |
|---|---|
| Procesamientos exitosos verificados | 1081 |
| Encontrados en el log de ms-processing (`JOB_COMPLETED job_id`) | 1081 / 1081 |
| Encontrados en el log de ms-gpu-pycuda (`GPU_COMPLETED request_id`) | 1081 / 1081 |
| Persistidos en Supabase (`processing_requests` + `gpu_metrics`) con estado COMPLETED | 1081 / 1081 |
| Diferencia máx. de `kernel_ms` API vs log GPU | 0.0000 ms (1081 comparados) |
| Diferencia máx. de `kernel_ms` API vs base de datos | 0.0000 ms (1081 comparados) |

## Corrida 2 (repetición del escenario principal)

| Fase | Solicitudes | Exitosas | 429 | Fallos | % error | Ventana (s) | Exitosas/s | Mediana completo (ms) | p95 completo (ms) | Mediana POST (ms) | Mediana kernel (ms) | p95 cola GPU (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Calentamiento (2 VU) | 13 | 13 | 0 | 0 | 0.0 | 32.3 | 0.40 | 4 624 | 6 393 | 2 524 | 0.200 | 0.0 |
| Carga 1 (2 VU) | 28 | 28 | 0 | 0 | 0.0 | 64.0 | 0.44 | 4 529 | 5 439 | 2 702 | 0.201 | 0.0 |
| Carga 2 (4 VU) | 60 | 60 | 0 | 0 | 0.0 | 63.2 | 0.95 | 4 166 | 5 088 | 2 179 | 0.199 | 0.0 |
| Carga 3 (8 VU) | 124 | 124 | 0 | 0 | 0.0 | 63.4 | 1.96 | 4 015 | 5 146 | 2 014 | 0.198 | 0.0 |

### Métricas HTTP frente al procesamiento completo (run2)

Cada tarea usa 2 peticiones HTTP: `POST /processing/jobs` y la descarga de la imagen final desde Supabase Storage (solo si el POST devolvió la URL). Las columnas HTTP cuentan **todas** las peticiones, también las de tareas fallidas o rechazadas; las de procesamiento completo solo cuentan tareas exitosas y verificadas. Una petición HTTP exitosa no equivale a un procesamiento completado.

| Fase | Tareas | Peticiones HTTP | POST: mediana / p95 (ms) | POST ≠ 200 | Descargas | Descarga: mediana / p95 (ms) | Descargas fallidas | % peticiones fallidas | Procesamientos exitosos | Completo: mediana / p95 (ms) |
|---|---|---|---|---|---|---|---|---|---|---|
| Calentamiento (2 VU) | 13 | 26 | 2 524 / 3 265 | 0 | 13 | 1 889 / 3 386 | 0 | 0.0 | 13 | 4 624 / 6 393 |
| Carga 1 (2 VU) | 28 | 56 | 2 702 / 3 433 | 0 | 28 | 1 650 / 2 652 | 0 | 0.0 | 28 | 4 529 / 5 439 |
| Carga 2 (4 VU) | 60 | 120 | 2 179 / 3 025 | 0 | 60 | 1 760 / 2 696 | 0 | 0.0 | 60 | 4 166 / 5 088 |
| Carga 3 (8 VU) | 124 | 248 | 2 014 / 2 845 | 0 | 124 | 1 930 / 2 738 | 0 | 0.0 | 124 | 4 015 / 5 146 |

Totales HTTP que reporta k6 para toda la ejecución. Incluyen también las peticiones de `setup` (inicio de sesión en Supabase Auth, catálogo de filtros y resultado de referencia) y del calentamiento, por eso no coinciden con la suma de las fases medidas:

| Resumen k6 | Peticiones HTTP | Peticiones/s | Mediana (ms) | p95 (ms) | Fallidas | Iteraciones (tareas) | Procesamientos exitosos |
|---|---|---|---|---|---|---|---|
| `summary_carga.json` | 461 | 1.74 | 2 089 | 2 983 | 0 (0.00 %) | 225 | 225 |

### Correlación de métricas GPU (run2)

| Comprobación | Resultado |
|---|---|
| Procesamientos exitosos verificados | 225 |
| Encontrados en el log de ms-processing (`JOB_COMPLETED job_id`) | 225 / 225 |
| Encontrados en el log de ms-gpu-pycuda (`GPU_COMPLETED request_id`) | 225 / 225 |
| Persistidos en Supabase (`processing_requests` + `gpu_metrics`) con estado COMPLETED | 225 / 225 |
| Diferencia máx. de `kernel_ms` API vs log GPU | 0.0000 ms (225 comparados) |
| Diferencia máx. de `kernel_ms` API vs base de datos | 0.0000 ms (225 comparados) |

## Consistencia entre corridas (escenario principal)

Variación = (run2 − run1) ÷ run1.

| Fase | Mediana run1 → run2 (ms) | Variación | p95 run1 → run2 (ms) | Variación | Exitosas/s run1 → run2 | Variación |
|---|---|---|---|---|---|---|
| Carga 1 (2 VU) | 4 781 → 4 529 | -5.3 % | 6 128 → 5 439 | -11.2 % | 0.41 → 0.44 | +6.3 % |
| Carga 2 (4 VU) | 4 163 → 4 166 | +0.1 % | 5 490 → 5 088 | -7.3 % | 0.92 → 0.95 | +3.0 % |
| Carga 3 (8 VU) | 4 067 → 4 015 | -1.3 % | 4 956 → 5 146 | +3.8 % | 1.94 → 1.96 | +0.9 % |

## Recuperación frente al escenario inicial (mismos 2 usuarios)

| Métrica | Carga 1 (antes del estrés) | Recuperación (después) |
|---|---|---|
| Mediana completo (ms) | 4 781 | 4 667 |
| p95 completo (ms) | 6 128 | 5 780 |
| Exitosas/s | 0.41 | 0.42 |
| % error | 0.0 | 0.0 |

## Detalle de fallos y rechazos (run1)

| Fase | Tipo | Detalle | Cantidad | Usuarios activos | Tiempo hasta el fallo (ms) |
|---|---|---|---|---|---|
| Estrés (8→32 VU) | Descarga de la imagen final fallida | descarga de Storage fallida (estado HTTP no registrado en esta versión) | 9 | 29–32 | 21 856–33 929 |
| Estrés (8→32 VU) | Error del backend | STORAGE_ERROR | 1 | 23–23 | — |

Resultados entregados a otro usuario o con imagen distinta de la referencia: **0**.

## Gráficas

![desglose_por_etapa](desglose_por_etapa.png)

![estres_por_nivel](estres_por_nivel.png)

![latencia_por_fase](latencia_por_fase.png)

![linea_de_tiempo_run1](linea_de_tiempo_run1.png)

![rendimiento_y_errores](rendimiento_y_errores.png)

