# Plan de carga, estrés y recuperación · 2026-12-04

Ejecutado con [`load-tests/run_plan.sh`](../../../../load-tests/run_plan.sh) (metodología en [`load-tests/README.md`](../../../../load-tests/README.md)).
Las tablas y gráficas completas están en [`analisis/resultados.md`](analisis/resultados.md); este documento resume e interpreta.

## Condiciones de ejecución

| Aspecto | Valor |
|---|---|
| Servidor | RTX 3050 Laptop (4 GB, CC 8.6), driver 621.24 · Ryzen 7 7435HS (8 núcleos / 16 hilos) · 15.8 GB RAM · Windows 11 Pro + Docker Desktop 28.5.1 (WSL2) · CUDA 13.4 en el contenedor ([`entorno.txt`](entorno.txt)) |
| Generador de carga | k6 2.4.0 **en el mismo equipo que el servidor**: compite por CPU y red con los servicios |
| Red | generador → Gateway por `localhost`; servicios → Supabase (nube, plan Free) por Internet doméstico |
| Capacidad GPU | `GPU_MAX_CONCURRENT_TASKS = 4`, `GPU_QUEUE_MAX_SIZE = 16` (valores por defecto) |
| Escenario representativo | `UPS_IDENTITY` con parámetros por defecto, JPEG de 1280×720 (resolución de la cámara de la app), imagen distinta por usuario, 2 usuarios autenticados |
| Alcance medido | **procesamiento completo** = `POST /processing/jobs` (Gateway → ms-processing → Storage + GPU → Storage → PostgREST) + descarga de la imagen final desde Supabase Storage |
| Verificación | cada respuesta: usuario correcto, PNG 1280×720 y SHA-256 igual a la referencia ([`referencia.json`](referencia.json)) |

El calentamiento (30 s) se excluye de todas las mediciones. Entre fases hay 10 s sin carga, y 15 s antes de la recuperación.

## Resultados principales

| Fase | Usuarios | Solicitudes | Exitosas/s | Mediana (s) | p95 (s) | Errores |
|---|---|---|---|---|---|---|
| Carga 1 | 2 | 25 | 0.41 | 4.78 | 6.13 | 0 % |
| Carga 2 | 4 | 60 | 0.92 | 4.16 | 5.49 | 0 % |
| Carga 3 | 8 | 124 | 1.94 | 4.07 | 4.96 | 0 % |
| Estrés · meseta 12 | 12 | 92 | 3.07 | 4.05 | 4.81 | 0 % |
| Estrés · meseta 16 | 16 | 120 | 4.00 | 4.05 | 4.89 | 0 % |
| Estrés · meseta 24 | 24 | 172 | 5.73 | 4.20 | 5.26 | 0 % |
| Estrés · meseta 32 | 32 | 192 | 6.07 | 4.50 | 5.78 | **5.2 %** |
| Recuperación | 2 | 27 | 0.42 | 4.67 | 5.78 | 0 % |
| *Repetición:* carga 1 / 2 / 3 | 2 / 4 / 8 | 28 / 60 / 124 | 0.44 / 0.95 / 1.96 | 4.53 / 4.17 / 4.02 | 5.44 / 5.09 / 5.15 | 0 % |

- **1 279 procesamientos exitosos y verificados** en las dos corridas, sin calentamiento. **Ningún resultado se entregó al usuario equivocado ni difirió de la referencia.**
- **Correlación:** el 100 % de los exitosos aparece con el mismo `job_id` en el log de ms-processing, en el log de ms-gpu-pycuda y en `gpu_metrics`. La diferencia de `kernel_ms` entre las cuatro fuentes es 0.0000 ms.
- **Rechazo controlado:** con la GPU limitada a 1 permiso + 0 en cola, una ráfaga de 40 dio 8 completadas y verificadas y 32 `429 GPU_QUEUE_FULL` ([`rafaga_capacidad_1/`](rafaga_capacidad_1/)). Con la capacidad por defecto no hubo ningún 429.

### Cómo se cuentan las métricas

- **Mediana, p95 y exitosas/s** se calculan solo con procesamientos **exitosos y verificados**: usuario correcto, PNG de 1280×720 y SHA-256 igual a la referencia.
- **Errores** son las tareas que no terminaron así: un `POST` distinto de 200 o una descarga fallida. **Rechazos** son las respuestas `429` y se cuentan aparte. Ninguno de los dos entra en las estadísticas de tiempo.
- **Exitosas/s** = exitosas ÷ ventana medida. La ventana va desde el inicio de la primera solicitud de la fase hasta el fin de la última.

### Métricas HTTP frente al procesamiento completo

Cada tarea hace **2 peticiones HTTP**:
1. `POST /processing/jobs`, que es síncrono: responde cuando la imagen ya está procesada y guardada.
2. La descarga del resultado desde Supabase Storage.

Por eso el número de peticiones es el doble que el de procesamientos, y el tiempo de cada petición es aproximadamente la mitad del procesamiento completo. Corrida 1 (tabla completa por fase y totales de k6 en [`resultados.md`](analisis/resultados.md)):

| Fase | Peticiones HTTP | POST mediana / p95 | Descarga mediana / p95 | Peticiones fallidas | Procesamientos exitosos | Completo mediana / p95 |
|---|---|---|---|---|---|---|
| Carga 1 (2 VU) | 50 | 2.71 / 3.40 s | 2.10 / 2.94 s | 0 | 25 | 4.78 / 6.13 s |
| Carga 2 (4 VU) | 120 | 2.04 / 2.96 s | 2.06 / 2.95 s | 0 | 60 | 4.16 / 5.49 s |
| Carga 3 (8 VU) | 248 | 1.92 / 2.65 s | 1.98 / 2.71 s | 0 | 124 | 4.07 / 4.96 s |
| Estrés (8→32 VU) | 1 681 | 2.19 / 3.04 s | 1.97 / 2.87 s | 10 (0.6 %) | 831 | 4.23 / 5.43 s |
| Recuperación (2 VU) | 54 | 2.44 / 3.35 s | 2.19 / 2.81 s | 0 | 27 | 4.67 / 5.78 s |

El resumen global de k6 (`summary_plan.json`) informa 2 140 peticiones HTTP, con mediana de 2.13 s y p95 de 2.93 s, y 9 fallidas (0.42 %). Esos valores **no son tiempos de procesamiento**:
- incluyen también el `setup` (inicio de sesión en Supabase Auth, catálogo y resultado de referencia) y el calentamiento;
- su mediana es la de una petición suelta, no la de una tarea completa.

El análisis cuenta 10 tareas fallidas y k6, 9 peticiones fallidas. Probablemente una de las descargas recibió una respuesta HTTP que k6 no marcó como error, pero que no era un PNG válido. Como el estado HTTP de esas descargas no se registró, no se puede confirmar cuál fue.

### Consistencia entre corridas

La corrida 2 repitió el calentamiento y las tres fases de carga en las mismas condiciones:

| Fase | Mediana | p95 | Exitosas/s |
|---|---|---|---|
| Carga 1 (2 VU) | 4.78 → 4.53 s (−5.3 %) | 6.13 → 5.44 s (−11.2 %) | 0.41 → 0.44 (+6.3 %) |
| Carga 2 (4 VU) | 4.16 → 4.17 s (+0.1 %) | 5.49 → 5.09 s (−7.3 %) | 0.92 → 0.95 (+3.0 %) |
| Carga 3 (8 VU) | 4.07 → 4.02 s (−1.3 %) | 4.96 → 5.15 s (+3.8 %) | 1.94 → 1.96 (+0.9 %) |

- **Las conclusiones se mantienen (verificado):**
  - las medianas varían como máximo un 5.3 % y las exitosas/s como máximo un 6.3 %;
  - en ambas corridas el rendimiento crece en proporción a los usuarios, no hay errores y la mediana con 2 usuarios es mayor que con 8.
- **La mayor diferencia está en el p95 de carga 1 (−11.2 %).** Esa fase tiene solo 25–28 solicitudes, así que su p95 depende de las 1 o 2 más lentas: es la estadística menos estable del plan. Con 60 y 124 solicitudes la variación del p95 baja al 7.3 % y al 3.8 %.
- **De dónde viene la diferencia de carga 1 (verificado):** el `POST` tardó lo mismo en ambas corridas (mediana 2.71 → 2.70 s). Lo que cambió fue la descarga desde Storage (2.10 → 1.65 s). La variación viene de la red y de Supabase, no del backend ni de la GPU. El kernel tardó igual: 0.20 ms en las dos corridas.

## Respuestas a las preguntas del análisis

### 1. ¿Cómo cambian tiempos, p95, exitosas/s y errores al aumentar la carga?
- **Rendimiento:** de 2 a 24 usuarios, las exitosas/s crecen casi en proporción a los usuarios (0.41 → 5.73). De 24 a 32 solo suben un 6 % (5.73 → 6.07).
- **Latencia:** la mediana se mantiene entre 4.0 y 4.2 s hasta 24 usuarios. Con 32 sube a 4.5 s, y el p95 pasa de 4.8 s a 5.8 s.
- **Errores:** 0 % hasta 24 usuarios. 5.2 % en la meseta de 32.
- **Detalle verificado:** la mediana con 2 usuarios (4.8 s) es algo mayor que con 8 (4.1 s), en ambas corridas. *Hipótesis:* con pocas solicitudes las conexiones HTTP hacia Supabase se reutilizan menos; no se midió.

### 2. ¿Qué límite se observó y qué componente lo explica?
- **Límite observado (verificado):** con **32 usuarios simultáneos** el sistema dejó de escalar (+6 % de rendimiento con +33 % de usuarios) y superó el criterio de error definido (5 %). Ese es el límite medido en este entorno. 32 también era el tope fijado de antemano para el estrés.
- **Componente (verificado):** los 10 fallos ocurrieron **en Supabase Storage, no en la GPU ni en el backend**:
  - 9 fueron descargas de la imagen final que fallaron tras 22–34 s, con 29–32 usuarios activos.
  - 1 fue un `502 STORAGE_ERROR` al subir un resultado.
  - En las 9 descargas, la respuesta de la API ya tenía el `job_id`, el usuario y las métricas correctos, y el job quedó `COMPLETED` en la base.
  - El estado HTTP de esas descargas no quedó registrado en esta versión del script (ya se corrigió para próximas ejecuciones).
- **Descartado (verificado):** la GPU. La espera en cola fue **0 ms** en todas las fases (p95 = 0), el kernel tardó lo mismo con 2 que con 32 usuarios (0.20–0.22 ms) y la utilización de los SM fue en promedio del **1 %** (máx. 19 %, [`run1_nvidia-smi-dmon.txt`](run1_nvidia-smi-dmon.txt)).
- **No se pudo separar (limitación):** el generador corre en el mismo equipo y comparte la misma conexión a Internet. Una parte de la degradación con 32 usuarios puede deberse al ancho de banda de bajada: 32 descargas de ≈ 750 KB en paralelo. No hay evidencia suficiente para atribuirla solo a Supabase o solo a la red local.

### 3. ¿Cómo se relaciona el tiempo GPU con el tiempo completo y las colas?
Mediana por etapa en la corrida 1 (de los logs de ms-processing y del registro de k6):

| Etapa | Carga 3 (8 VU) | Estrés |
|---|---|---|
| Crear el registro en PostgREST | 203 ms | 212 ms |
| Subir el original a Storage + procesar en GPU (en paralelo) | 453 ms | 486 ms |
| Guardar el resultado en Storage | 601 ms | 678 ms |
| Persistir métricas y estado | 401 ms | 428 ms |
| **Kernel CUDA** (eventos CUDA) | **0.196 ms** | **0.204 ms** |
| Descarga de la imagen final por el cliente | 1 982 ms | 1 964 ms |
| **Procesamiento completo** | **4 067 ms** | **4 227 ms** |

El kernel representa **menos del 0,01 %** del tiempo completo. Un permiso de GPU se ocupa unos 1–2 ms (kernel más transferencias), mientras que un trabajo tarda unos 4 s.
Por eso, con 32 usuarios, la cola de 4 permisos más 16 lugares nunca acumuló esperas. **El tiempo se reparte casi a partes iguales entre el `POST`, que es sobre todo E/S con Supabase (≈ 47 %), y la descarga del PNG (≈ 49 %).**
Las demoras no se deben al cálculo ni a las colas, sino al resto del sistema.

### 4. ¿El servicio se recupera y mantiene la correspondencia?
**Sí (verificado).** Después del estrés, la fase de recuperación (mismos 2 usuarios que en carga 1) dio:

| | Carga 1 (antes) | Recuperación (después) |
|---|---|---|
| Mediana | 4 781 ms | 4 667 ms |
| p95 | 6 128 ms | 5 780 ms |
| Exitosas/s | 0.41 | 0.42 |
| Errores | 0 % | 0 % |

Los 27 resultados de la recuperación tienen el SHA-256 de su referencia y el `userId` correcto. No quedaron solicitudes `PROCESSING` colgadas: todas las exitosas tienen estado `COMPLETED` en la base.
La validación funcional también comprueba la recuperación tras entradas inválidas ([`funcional/`](funcional/): 42/42 checks).

### 5. Mejoras propuestas y limitaciones
**Mejoras concretas** (no implementadas; los efectos son hipótesis por medir):
1. **Resultado en un formato más liviano.** El PNG sin pérdida de 1280×720 pesa ≈ 750 KB. Usar WebP o JPEG de alta calidad para el feed reduciría la subida (≈ 0.6 s) y la descarga (≈ 2 s), que juntas son ≈ 65 % del tiempo.
2. **Persistir métricas y estado en una sola llamada** (una función RPC de PostgreSQL) en vez de varias solicitudes a PostgREST, que hoy suman ≈ 0.6 s por trabajo.
3. **Reintento con backoff** al guardar en Storage y en la descarga del cliente, para cubrir fallos transitorios como los 10 observados con 32 usuarios.

**Limitaciones del entorno que condicionan las conclusiones:**
- El generador está en el mismo equipo que el servidor.
- Supabase Free es compartido y está en la nube, con latencia de Internet doméstico.
- Una sola GPU de portátil.
- El estrés tuvo un tope de 32 usuarios para no agotar la cuota de Storage y transferencia del plan Free: cada trabajo deja ≈ 0.8 MB y se descarga ≈ 0.75 MB.
- No se exigía comparar con CPU, y no se hizo.

## Archivos

| Archivo | Contenido |
|---|---|
| [`analisis/resultados.md`](analisis/resultados.md) | Todas las tablas: por fase, mesetas de estrés, métricas HTTP frente al procesamiento completo, correlación, consistencia, recuperación y detalle de fallos |
| `analisis/*.png` | Gráficas: latencia por fase, rendimiento y errores, línea de tiempo, desglose por etapa, estrés por nivel |
| `analisis/resumen_fases_run*.csv`, `estres_por_nivel_run1.csv`, `http_vs_completo_run*.csv` | Tablas exportadas en CSV |
| `analisis/jobs_run1.csv`, `jobs_run2.csv` | Una fila por solicitud con las 4 fuentes unidas por `job_id` |
| `run1/`, `run2/`, `funcional/` | Resúmenes k6 (JSON), registro por solicitud, logs de ms-processing y ms-gpu-pycuda, y export de `gpu_metrics` (CSV) |
| `rafaga_capacidad_1/` | Demostración del rechazo `429` con la capacidad reducida |
| `referencia.json`, `sample_*.jpg` | Resultado validado (SHA-256) e imágenes de entrada |
