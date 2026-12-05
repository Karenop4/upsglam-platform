# UPSGlam Platform

Red social móvil de fotografía con **procesamiento paralelo de imágenes en GPU**
(filtros CUDA propios ejecutados con PyCUDA). Proyecto interciclo de
Computación Paralela — Universidad Politécnica Salesiana.

## Arquitectura

```mermaid
flowchart LR
    App[Flutter mobile-app] -->|HTTPS/HTTP + JWT| GW[api-gateway :8080]
    App -->|Auth / Realtime| SB[(Supabase)]
    subgraph backend [red backend]
        GW --> SOC[ms-social :8081]
        GW --> PROC[ms-processing :8082]
    end
    subgraph gpu [red gpu-internal · sin internet]
        PROC --> GPU[ms-gpu-pycuda :8000<br/>NVIDIA CUDA]
    end
    SOC -->|PostgREST + RLS| SB
    PROC -->|PostgREST / Storage| SB
```

| Componente | Stack | Responsabilidad |
|---|---|---|
| `mobile-app/` | Flutter | Cliente: login/registro con Supabase Auth, feed + Realtime, historias de 24 h, cámara con vista previa GLSL en vivo, procesamiento en GPU, seguidores, búsqueda por username y perfil. |
| `services/api-gateway/` | Spring Cloud Gateway (WebFlux) | Único punto de entrada: valida JWT, propaga identidad, enruta, timeouts y circuit breaker. |
| `services/ms-social/` | Spring WebFlux | Perfiles, publicaciones, comentarios, likes, historias de 24 h y seguidores sobre PostgREST. |
| `services/ms-processing/` | Spring WebFlux | Orquesta trabajos de procesamiento, Storage, historial y métricas GPU. |
| `services/ms-gpu-pycuda/` | FastAPI + PyCUDA | Ejecuta los 6 kernels CUDA con concurrencia acotada (429 al saturarse). |
| Supabase | PostgreSQL · Auth · Storage · Realtime | Persistencia con Row Level Security, autenticación y archivos. |

## Requisitos

- Docker Engine con Docker Compose v2.
- GPU NVIDIA con driver instalado y **NVIDIA Container Toolkit** (ver
  [gpu-environment.md](docs/architecture/gpu-environment.md)).
- Proyecto de Supabase con las migraciones de `docs/database/migrations/` aplicadas.
- Para desarrollo local: JDK 21+, Python 3.11+ (con PyCUDA si se quieren correr los kernels), Flutter SDK y [k6](https://grafana.com/docs/k6/latest/set-up/install-k6/) para la prueba de carga.

## Puesta en marcha

```bash
# 1. Configuración (nunca se versiona .env)
cp .env.example .env        # completar con los datos del proyecto Supabase

# 2. Base de datos: ejecutar en el SQL Editor de Supabase, en orden
#    docs/database/migrations/001_initial_schema.sql
#    docs/database/migrations/002_restrict_processing_updates.sql
#    docs/database/migrations/003_processing_history_hardening.sql
#    docs/database/migrations/004_stories.sql
#    docs/database/migrations/005_follows.sql
#    docs/database/migrations/006_story_reactions.sql
#    docs/database/migrations/seed.sql

# 3. Levantar el stack (cada servicio espera a que sus dependencias estén healthy)
docker compose up -d --build
docker compose ps

# 4. Verificación
curl -s localhost:8080/actuator/health      # {"status":"UP"}
curl -s localhost:8080/api/v1/social/posts  # 401 sin token
```

La app móvil apunta automáticamente a `http://localhost:8080` en Web y a
`http://10.0.2.2:8080` en emulador Android; en un dispositivo físico configure
la IP de la máquina host desde la pantalla de ajustes (`⚙️`). Para instalar la
APK, abrir el puerto en la red local, configurar la URL de la API y generar la APK, vea
[mobile-app/README.md § APK de Android](mobile-app/README.md#apk-de-android).

> **Después de cada `git pull`, reconstruya las imágenes** (`docker compose up -d --build`).
> `docker compose up -d` sin `--build` reutiliza las imágenes anteriores y ejecuta código viejo.

## Filtros CUDA

Los 6 kernels son propios (`services/ms-gpu-pycuda/app/infrastructure/cuda/kernels/`), con un hilo por píxel en bloques de 16×16. Detalle matemático en [filters.md](docs/architecture/filters.md).

| Código | Nombre | Tipo | Parámetros (default · rango) | Responsable |
|---|---|---|---|---|
| `MEDIA` | Media (box blur) | Convolución | `kernelSize` 5 · {3, 5, …, 15} | Karen |
| `NITIDEZ` | Nitidez (sharpen) | Convolución | `intensity` 1.0 · [0.1, 5.0] | Karen |
| `LAPLACIANO` | Laplaciano (bordes) | Convolución | `intensity` 1.0 · [0.2, 3.0] | Karen |
| `EXTRA_1` | Neón Cyber (glitch RGB) | Convolución no lineal (Sobel) + color | `kernelSize` 10 · [2, 30] (desplazamiento) · `intensity` 1.0 · [0.2, 3.0] | Karen |
| `UPS_IDENTITY` | Semitono UPS | Semitono a 45° + composición con el logo UPS | `kernelSize` 10 · [6, 24] (celda) · `intensity` 0.85 · [0, 1] (opacidad del logo) | Andrés |
| `EXTRA_2` | Pixel Art | Reducción en memoria compartida + paleta de 12 bits | `kernelSize` 80 · {32, 48, 64, 80, 96, 128, 160} (bloques) | Andrés |

La fuente de verdad es [`filter_registry.py`](services/ms-gpu-pycuda/app/application/filter_registry.py), que la app consulta en `GET /api/v1/processing/filters`.

## API pública

Todo pasa por el Gateway (`http://<host>:8080/api/v1`) con `Authorization: Bearer <JWT de Supabase>`. El contrato completo está en [openapi.yaml](docs/architecture/openapi.yaml).

| Área | Endpoints |
|---|---|
| Procesamiento | `GET /processing/filters` · `POST /processing/jobs` (multipart: `image`, `filterCode`, `kernelSize?`, `intensity?`) · `GET /processing/jobs/{id}` · `GET /processing/history` |
| Perfiles | `GET`/`PATCH /social/profile/me` · `GET /social/profile/search?q=` · `GET /social/profile/{id}` |
| Seguidores | `POST`/`DELETE /social/profile/{id}/follow` · `GET /social/profile/{id}/followers` · `GET /social/profile/{id}/following` |
| Publicaciones | `GET`/`POST /social/posts` · `PATCH`/`DELETE /social/posts/{id}` |
| Interacciones | `POST`/`DELETE /social/posts/{id}/likes` · `GET`/`POST /social/posts/{id}/comments` · `DELETE /social/comments/{id}` |
| Historias (24 h) | `GET`/`POST /social/stories` · `DELETE /social/stories/{id}` · `PUT`/`DELETE /social/stories/{id}/reaction` (reacciones con emoji) |

Las rutas `/internal/gpu/**` de `ms-gpu-pycuda` no son accesibles desde el Gateway (responde 403).

## Configuración

Todas las variables están en [`.env.example`](.env.example); las que no se definan toman el valor por defecto de `docker-compose.yml`.

| Variable | Default | Efecto |
|---|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_JWKS_URL` | — | Proyecto de Supabase y validación de los JWT. |
| `SUPABASE_SERVICE_ROLE_KEY` | — | Solo para `ms-processing` (escritura del historial y del bucket privado). Nunca va a la app. |
| `SUPABASE_STORAGE_BUCKET` / `SUPABASE_PRIVATE_BUCKET` | `upsglam-images` / `upsglam-originals` | Bucket público de resultados y bucket privado de originales. |
| `SIGNED_URL_TTL_SECONDS` | `3600` | Validez de las URLs firmadas de las imágenes originales. |
| `GPU_MAX_CONCURRENT_TASKS` | `4` | Solicitudes que usan la GPU a la vez. |
| `GPU_QUEUE_MAX_SIZE` | `16` | Solicitudes en espera; al superarla se responde `429 GPU_QUEUE_FULL`. |
| `GPU_TASK_TIMEOUT_SECONDS` | `15` | Espera máxima en cola (`503 GPU_QUEUE_TIMEOUT`). |
| `GPU_MAX_FILE_SIZE_MB` | `10` | Tamaño máximo de imagen; el Gateway corta antes con `413`. |
| `GPU_MAX_IMAGE_WIDTH` / `GPU_MAX_IMAGE_HEIGHT` | `4096` | Dimensiones máximas. |
| `MS_SOCIAL_TIMEOUT` / `MS_PROCESSING_TIMEOUT` | `10s` / `60s` | Timeout del Gateway hacia cada servicio. |

## Problemas comunes

| Síntoma | Causa y solución |
|---|---|
| El comportamiento no coincide con el código | Imágenes viejas: `docker compose up -d --build`. |
| `ms-gpu-pycuda` no queda `healthy` o `/health` da 503 | Falta el driver NVIDIA o el NVIDIA Container Toolkit. No existe fallback a CPU (ver [gpu-environment.md](docs/architecture/gpu-environment.md)). |
| `401` con un token recién emitido | El token es de otro proyecto de Supabase o `SUPABASE_JWKS_URL` no coincide con `SUPABASE_URL`. |
| `503` del Gateway con `"path":"/fallback/processing"` | `ms-processing` está caído o su circuit breaker está abierto (15 s tras ≥ 50 % de fallos). Revise `docker compose logs ms-processing`. |
| La app en un celular físico no conecta | Configure `http://<IP del host>:8080` en ajustes (`⚙️`); `localhost` solo sirve en Web. |
| En Git Bash, `docker compose run -v ./x:/workspace/x` monta una ruta rara | Anteponga `MSYS_NO_PATHCONV=1`. |
| `k6: command not found` tras instalarlo | Abra una terminal nueva o use `"C:\Program Files\k6\k6.exe"`. |

## Documentación

| Documento | Contenido |
|---|---|
| [docs/architecture/openapi.yaml](docs/architecture/openapi.yaml) | Contrato REST (Contract-First) de todos los endpoints. |
| [docs/architecture/api-gateway.md](docs/architecture/api-gateway.md) | Seguridad JWT, enrutamiento, errores, configuración y pruebas del Gateway. |
| [docs/architecture/ms-social.md](docs/architecture/ms-social.md) | Arquitectura hexagonal, PostgREST con RLS, endpoints y pruebas de `ms-social`. |
| [docs/architecture/ms-processing.md](docs/architecture/ms-processing.md) | Flujo de `POST /processing/jobs`, Storage, historial, errores y logs para la prueba de carga. |
| [docs/architecture/concurrency-policy.md](docs/architecture/concurrency-policy.md) | Semáforo GPU, cola acotada, rechazo 429 y recuperación de trabajos huérfanos. |
| [docs/architecture/filters.md](docs/architecture/filters.md) | Catálogo matemático de los 6 filtros CUDA. |
| [docs/architecture/gpu-environment.md](docs/architecture/gpu-environment.md) | Requisitos NVIDIA, imagen CUDA y política sin fallback a CPU. |
| [docs/database/modelo-relacional.md](docs/database/modelo-relacional.md) | Diagrama del modelo relacional ([PNG](docs/database/modelo-relacional.png)), claves, restricciones y permisos RLS. |
| [docs/database/migrations/](docs/database/migrations/) | Esquema, políticas RLS, Storage, Realtime y datos semilla. |
| [load-tests/](load-tests/README.md) | Plan k6 automatizado: validación funcional, 3 niveles de carga, estrés, recuperación y análisis. |
| [docs/evidence/](docs/evidence/README.md) | Evidencias de ejecución GPU y pruebas de carga para la defensa. |

## Pruebas

```bash
# Unitarias / integración (servicios Java, sin Supabase real: PostgREST stubbed)
(cd services/api-gateway   && ./mvnw clean verify)
(cd services/ms-social     && ./mvnw test)
(cd services/ms-processing && ./mvnw test)

# Servicio GPU: registro de filtros, rutas y cola sin GPU; los kernels contra
# referencias NumPy solo si hay GPU NVIDIA (si no, esos tests se omiten)
(cd services/ms-gpu-pycuda && python -m unittest discover -s tests -v)
# dentro de la imagen CUDA: ver el comando en docs/evidence/README.md (la imagen no incluye tests/)

# Análisis estático y pruebas de la app móvil
(cd mobile-app && flutter analyze && flutter test)

# Plan automatizado de carga, estrés y recuperación (k6); requiere el stack levantado.
# Crea 2 usuarios de prueba, ejecuta todo (~20 min), analiza y limpia. Ver load-tests/README.md
python load-tests/test_users.py create ~/k6_users.json
bash load-tests/run_plan.sh ~/k6_users.json docs/evidence/load/$(date +%F)_plan
python load-tests/test_users.py delete ~/k6_users.json
```

## Resultados de rendimiento

Plan ejecutado el 2026-12-04 a través del Gateway, con 2 usuarios autenticados, en una RTX 3050 Laptop con Supabase Free.
Escenario representativo: `UPS_IDENTITY` sobre 1280×720. **Procesamiento completo** = envío + procesamiento + descarga de la imagen final; en cada solicitud se verifican el usuario y el SHA-256 contra la referencia.
Análisis completo en [docs/evidence/load/2026-12-04_plan/](docs/evidence/load/2026-12-04_plan/README.md).

| Fase | Usuarios | Exitosas/s | Mediana | p95 | Errores |
|---|---|---|---|---|---|
| Carga 1 / 2 / 3 | 2 / 4 / 8 | 0,41 / 0,92 / 1,94 | 4,8 / 4,2 / 4,1 s | 6,1 / 5,5 / 5,0 s | 0 % |
| Estrés (mesetas) | 12 / 16 / 24 / 32 | 3,1 / 4,0 / 5,7 / 6,1 | 4,05 / 4,05 / 4,20 / 4,50 s | 4,8 / 4,9 / 5,3 / 5,8 s | 0 / 0 / 0 / **5,2 %** |
| Recuperación | 2 | 0,42 | 4,7 s | 5,8 s | 0 % |
| Repetición de carga 1 / 2 / 3 | 2 / 4 / 8 | 0,44 / 0,95 / 1,96 | 4,5 / 4,2 / 4,0 s | 5,4 / 5,1 / 5,2 s | 0 % |

- **Corrección:** 1 279 procesamientos verificados. Ningún resultado se entregó al usuario equivocado ni difirió de la referencia. Las métricas GPU coinciden por `job_id` entre la API, los logs y `gpu_metrics`.
- **Límite observado:** con 32 usuarios el rendimiento dejó de crecer y hubo 5,2 % de fallos, todos en Supabase Storage. Recuperación completa al bajar la carga.
- **Cuello de botella:** el kernel CUDA tarda **0,2 ms, menos del 0,01 %** de los ≈ 4 s de un trabajo. La espera en la cola GPU fue 0 ms y los SM trabajaron al ~1 %. El tiempo se va en E/S con Supabase y en la descarga del PNG (≈ 750 KB).
- **Rechazo controlado:** con la GPU limitada a 1 permiso + 0 en cola, una ráfaga de 40 dio 8 completadas y 32 `429 GPU_QUEUE_FULL`.

**Hallazgo corregido:** el bulkhead por defecto de Spring Cloud CircuitBreaker limitaba el Gateway a 25 llamadas concurrentes. Una ráfaga recibía `503` y el circuit breaker se abría para todos los usuarios. Se desactivó y se añadió una prueba de regresión (ver [api-gateway.md](docs/architecture/api-gateway.md)).

## Seguridad

- Los secretos viven solo en `.env` (ignorado por git); `.env.example` contiene
  únicamente placeholders.
- Solo el Gateway publica un puerto; el servicio GPU está en una red sin salida
  a internet.
- Contenedores sin root, `no-new-privileges`, `cap_drop: ALL` y límites de memoria.
- El acceso a datos se autoriza con RLS de Supabase usando el JWT del usuario;
  `SUPABASE_SERVICE_ROLE_KEY` se reserva para tareas de sistema de `ms-processing`.

## Estado

| Componente | Estado |
|---|---|
| api-gateway | ✅ Implementado y probado (15 pruebas de integración; sin bulkhead, la contrapresión es de la GPU) |
| Infraestructura Docker | ✅ Imágenes y compose verificados con CUDA 13.4 en RTX 50xx y RTX 3050 Laptop |
| ms-social | ✅ Perfiles, posts, likes, comentarios, historias de 24 h con reacciones y seguidores (16 pruebas de integración) |
| ms-processing | ✅ Orquestación reactiva GPU → Storage → historial con métricas y recuperación de huérfanos (8 pruebas) |
| ms-gpu-pycuda | ✅ 6 kernels CUDA propios, cola acotada con 429, métricas con eventos CUDA (44 pruebas; las 13 de kernels se validan contra NumPy en la GPU, también dentro de la imagen Docker) |
| mobile-app | ✅ Auth, Feed + Realtime, Historias 24 h, cámara con shaders GLSL, procesamiento GPU con comparación original vs resultado, descarga de imágenes, seguidores, búsqueda y perfil |
| Pruebas de carga | ✅ Plan automatizado (funcional 42/42, 3 niveles, estrés hasta 32 VU, recuperación y repetición) con CSV, JSON, gráficas y correlación por `job_id` |
| Evidencias | ✅ GPU, suites de pruebas, plan de carga y [modelo relacional](docs/database/modelo-relacional.md) en [docs/](docs/evidence/README.md) · 🚧 faltan capturas de la app |

### Pendiente

- [ ] Capturas de pantalla de la app (feed, cámara con filtros, historias, perfil e historial GPU) y de `nvidia-smi` bajo carga en [docs/evidence/screenshots/](docs/evidence/README.md).
- [x] Generar la APK de Android ([instrucciones](mobile-app/README.md#apk-de-android)).
- [ ] Demostrar el acceso desde un celular en la red local, con evidencia en capturas.
- [ ] Informe PDF y presentación.
- [ ] Al terminar las pruebas: `python load-tests/test_users.py delete <credenciales>` para eliminar los usuarios de prueba y sus datos.
