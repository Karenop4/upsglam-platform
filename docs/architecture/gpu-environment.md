<!--
Capa: Infrastructure / Architecture Documentation
Responsabilidad: Documentar los requisitos de entorno NVIDIA GPU, drivers CUDA,
  NVIDIA Container Toolkit y diagnóstico sin fallback silencioso a CPU.
Regla de Dependencia: Documentación técnica de infraestructura vinculada a
  docker-compose.yml y services/ms-gpu-pycuda/app/infrastructure/cuda/context_manager.py.
-->
# Entorno de Ejecución GPU (NVIDIA CUDA & PyCUDA)

## 1. Requisitos del host
- **GPU:** tarjeta NVIDIA con soporte CUDA (Compute Capability >= 5.0).
- **Driver NVIDIA:** instalado en el host, con `nvidia-smi` operativo.
- **NVIDIA Container Toolkit:** configurado en Docker para habilitar `capabilities: [gpu]` en `docker-compose.yml`. En Windows, Docker Desktop con backend WSL2 ya incluye el runtime `nvidia`.

## 2. Entorno validado (servidor de desarrollo y pruebas)

| Componente | Versión / modelo |
|---|---|
| GPU | NVIDIA GeForce RTX 3050 Laptop GPU, 4 GB VRAM, compute capability 8.6 |
| CPU / RAM | AMD Ryzen 7 7435HS / 16 GB |
| Sistema operativo | Windows 11 Pro 10.0.26200 + WSL2 (docker-desktop) |
| Driver NVIDIA | 621.24 |
| CUDA (contenedor) | `nvidia/cuda:13.4.3-devel-ubuntu24.04` (nvcc 13.4) |
| Python (contenedor) | 3.12 (Ubuntu 24.04) |
| PyCUDA / NumPy / Pillow | 2026.1 / 2.4.1 / 13.0.0 (`requirements.txt`) |
| FastAPI / Uvicorn | 0.128.0 / 0.40.0 |
| Docker | 28.5.1 (Docker Desktop) |

## 3. Política estricta: prohibido el fallback silencioso a CPU
- Al arrancar, `CudaContextManager` ejecuta `cuda.init()`, verifica `Device.count() > 0` y retiene el contexto primario del dispositivo `GPU_DEVICE_INDEX`.
- Si no hay GPU accesible, o PyCUDA no carga:
  - El servicio **sigue arrancando**, para poder diagnosticar.
  - `GET /internal/gpu/health` responde **503** con el motivo exacto: driver, toolkit o `deploy.resources` del compose.
  - `POST /internal/gpu/process` responde **`503 GPU_UNAVAILABLE`**.
  - Nunca se procesan filtros en CPU.
- `GET /internal/gpu/health/gpu` reporta:
  - dispositivo, compute capability, número de SM, VRAM libre y total, y versión de driver y de CUDA;
  - estado por filtro (`READY`, `COMPILE_ERROR`, `ASSET_MISSING`);
  - la cola de concurrencia y el almacén temporal.

## 4. Imagen y despliegue
- **Imagen base:** `nvidia/cuda:13.4.3-devel-ubuntu24.04`. Incluye `nvcc`, que PyCUDA necesita para compilar los kernels `.cu` (se compilan una vez al arrancar y quedan en la caché de PyCUDA).
- **Usuario sin privilegios:** `app` (uid 10001), con `no-new-privileges` y `cap_drop: ALL`.
- **Red aislada:** el servicio solo está en la red `gpu-internal` (`internal: true`), sin salida a internet y alcanzable únicamente por `ms-processing`. El API Gateway no lo enruta.
- **Un único worker de uvicorn:** el contexto CUDA, la cola y el almacén temporal viven en memoria del proceso.
- **Healthcheck:** `GET /internal/gpu/health` cada 15 s.

## 5. Verificación rápida
```bash
docker compose build ms-gpu-pycuda
docker compose up -d ms-gpu-pycuda
docker compose exec ms-gpu-pycuda python3 -c "import urllib.request,json;print(json.load(urllib.request.urlopen('http://localhost:8000/internal/gpu/health/gpu')))"
docker compose logs ms-gpu-pycuda | grep -E "CUDA_INIT|KERNEL_COMPILED|GPU_COMPLETED"
```
