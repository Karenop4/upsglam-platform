"""
Capa: Infrastructure (CUDA Kernel Executor)
Responsabilidad: Implementación PyCUDA de KernelExecutorPort:
  - Compila cada .cu del registro una sola vez al arrancar (SourceModule). Si un
    archivo no compila, solo ese filtro queda no disponible (diagnóstico en
    /health/gpu); el resto del servicio sigue operativo.
  - Carga los assets gráficos (p. ej. el logo UPS) en VRAM una sola vez.
  - Por solicitud: stream propio, buffers pinned en host, reserva/liberación de
    VRAM, copia H2D asíncrona, lanzamiento 2D, copia D2H y medición con eventos
    CUDA (kernel y transferencias por separado).
Regla de Dependencia: Puede importar pycuda, numpy y Pillow (solo para decodificar
  assets). Implementa el puerto definido en Application; no conoce HTTP.

Distribución de trabajo: block = LaunchConfig.block (16x16x1 = 256 hilos,
múltiplo de 32 para warps completos); grid = (ceil(W/bx), ceil(H/by), 1) salvo
que el filtro defina grid_for (EXTRA_2: un bloque por celda). Un hilo por píxel; los hilos sobrantes del
último bloque salen por el guard de límites y se cuentan en total_threads porque
sí se lanzan.
"""
from __future__ import annotations

import logging
from pathlib import Path
from typing import Dict, Iterable, Tuple

import numpy as np
import pycuda.driver as cuda
from pycuda.compiler import SourceModule
from PIL import Image

from app.application.filter_registry import FilterSpec, LaunchConfig
from app.domain.entities import GpuMetrics
from app.domain.exceptions import GpuProcessingError, GpuUnavailableError
from app.infrastructure.cuda.context_manager import CudaContextManager
from app.infrastructure.cuda.event_timer import CudaEventTimer

log = logging.getLogger("upsglam.gpu")

_NUMPY_TYPES = {"int32": np.int32, "float32": np.float32}

# Errores que dejan el contexto CUDA inutilizable ("sticky errors").
_STICKY_MARKERS = ("illegal address", "illegal instruction", "misaligned", "launch failed", "unspecified launch failure")


class _GpuAsset:
    def __init__(self, name: str, pixels: np.ndarray) -> None:
        self.name = name
        self.height, self.width, self.channels = pixels.shape
        self.device = cuda.mem_alloc(pixels.nbytes)
        cuda.memcpy_htod(self.device, np.ascontiguousarray(pixels))

    def launch_args(self) -> tuple:
        return (self.device, np.int32(self.width), np.int32(self.height), np.int32(self.channels))


class PyCudaKernelExecutor:
    """Ejecuta un FilterSpec en la GPU y devuelve (imagen, GpuMetrics)."""

    def __init__(self, context: CudaContextManager, kernels_dir: Path, assets_dir: Path) -> None:
        self._ctx = context
        self._kernels_dir = kernels_dir
        self._assets_dir = assets_dir
        self._modules: Dict[str, SourceModule] = {}
        self._compile_errors: Dict[str, str] = {}
        self._assets: Dict[str, _GpuAsset] = {}
        self._asset_errors: Dict[str, str] = {}
        self._corrupted: str = ""

    # ------------------------------------------------------------- arranque
    def warm_up(self, specs: Iterable[FilterSpec]) -> None:
        """Compila los kernels y sube los assets. Requiere contexto disponible."""
        if not self._ctx.available:
            return
        specs = list(specs)
        with self._ctx.activate():
            for source_file in sorted({s.source_file for s in specs}):
                path = self._kernels_dir / source_file
                try:
                    # PyCUDA escribe el fuente con la codificación del sistema
                    # (cp1252 en Windows): se normaliza a ASCII para que los
                    # comentarios con tildes o símbolos (√, Σ) no impidan compilar.
                    source = path.read_text(encoding="utf-8").encode("ascii", "replace").decode("ascii")
                    self._modules[source_file] = SourceModule(source, no_extern_c=True)
                    log.info("KERNEL_COMPILED file=%s", source_file)
                except Exception as exc:
                    self._compile_errors[source_file] = str(exc).strip().splitlines()[-1][:300]
                    log.error("KERNEL_COMPILE_FAILED file=%s error=%s", source_file, exc)
            for name in sorted({a for s in specs for a in s.assets}):
                try:
                    with Image.open(self._assets_dir / f"{name}.png") as img:
                        rgba = np.asarray(img.convert("RGBA"), dtype=np.uint8)
                    self._assets[name] = _GpuAsset(name, rgba)
                    log.info("ASSET_LOADED name=%s size=%dx%d", name, rgba.shape[1], rgba.shape[0])
                except Exception as exc:
                    self._asset_errors[name] = str(exc)[:300]
                    log.error("ASSET_LOAD_FAILED name=%s error=%s", name, exc)

    def filter_status(self, specs: Iterable[FilterSpec]) -> Dict[str, str]:
        status = {}
        for s in specs:
            if s.source_file in self._compile_errors:
                status[s.code] = f"COMPILE_ERROR: {self._compile_errors[s.source_file]}"
            elif s.source_file not in self._modules:
                status[s.code] = "NOT_COMPILED"
            elif any(a not in self._assets for a in s.assets):
                status[s.code] = "ASSET_MISSING"
            else:
                status[s.code] = "READY"
        return status

    @property
    def corrupted(self) -> str:
        return self._corrupted

    # ------------------------------------------------------------ ejecución
    def execute(
        self,
        spec: FilterSpec,
        pixels: np.ndarray,
        launch: LaunchConfig,
    ) -> Tuple[np.ndarray, GpuMetrics]:
        if self._corrupted:
            raise GpuUnavailableError(f"Contexto CUDA inutilizable tras un error previo: {self._corrupted}. Reinicie el servicio.")
        if pixels.dtype != np.uint8 or pixels.ndim != 3 or pixels.shape[2] != 3:
            raise GpuProcessingError("La imagen debe ser RGB uint8 (HxWx3).")

        module = self._modules.get(spec.source_file)
        if module is None:
            reason = self._compile_errors.get(spec.source_file, "no compilado")
            raise GpuProcessingError(f"El kernel de {spec.code} no está disponible ({reason}).")
        missing = [a for a in spec.assets if a not in self._assets]
        if missing:
            raise GpuProcessingError(f"Recursos gráficos no cargados para {spec.code}: {', '.join(missing)}.")

        height, width, channels = pixels.shape
        bx, by, bz = launch.block
        grid = launch.grid(width, height)
        total_threads = grid[0] * grid[1] * grid[2] * bx * by * bz
        scalars = [_NUMPY_TYPES[c_type](value) for c_type, value in launch.kernel_args]
        asset_args = [arg for name in spec.assets for arg in self._assets[name].launch_args()]

        launched = False
        d_in = d_out = host_in = host_out = stream = timer = None
        with self._ctx.activate():
            try:
                function = module.get_function(spec.function_name)
                stream = cuda.Stream()
                host_in = cuda.pagelocked_empty(pixels.shape, np.uint8)
                host_in[...] = pixels
                host_out = cuda.pagelocked_empty(pixels.shape, np.uint8)
                d_in = cuda.mem_alloc(pixels.nbytes)
                d_out = cuda.mem_alloc(pixels.nbytes)

                timer = CudaEventTimer(stream)
                timer.mark("start")
                cuda.memcpy_htod_async(d_in, host_in, stream)
                timer.mark("h2d")
                function(
                    d_in, d_out, np.int32(width), np.int32(height), np.int32(channels),
                    *scalars, *asset_args,
                    block=(bx, by, bz), grid=grid, stream=stream,
                )
                launched = True
                timer.mark("kernel")
                cuda.memcpy_dtoh_async(host_out, d_out, stream)
                timer.mark("d2h")
                timer.synchronize()  # aquí aparecen los errores asíncronos del kernel

                metrics = GpuMetrics(
                    width=width,
                    height=height,
                    block_dim=(bx, by, bz),
                    grid_dim=grid,
                    total_threads=total_threads,
                    kernel_time_ms=timer.elapsed_ms("h2d", "kernel"),
                    transfer_time_ms=timer.elapsed_ms("start", "h2d") + timer.elapsed_ms("kernel", "d2h"),
                    device_name=self._ctx.device_name,
                )
                result = np.array(host_out, copy=True)  # fuera de memoria pinned
            except cuda.Error as exc:
                message = str(exc)
                if any(marker in message.lower() for marker in _STICKY_MARKERS):
                    self._corrupted = message[:200]
                    log.critical("CUDA_CONTEXT_CORRUPTED filter=%s error=%s", spec.code, message)
                raise GpuProcessingError(f"Error CUDA en {spec.code}: {message[:200]}", launched=launched) from exc
            finally:
                # Liberación explícita con el contexto aún activo en este hilo:
                # si se dejara al GC, ocurriría después del pop() y PyCUDA no
                # podría liberar VRAM / memoria pinned / streams (fuga bajo carga).
                for buf in (d_in, d_out):
                    if buf is not None:
                        try:
                            buf.free()
                        except cuda.Error:
                            pass
                for host in (host_in, host_out):
                    if host is not None:
                        try:
                            host.base.free()
                        except cuda.Error:
                            pass
                if timer is not None:
                    timer.release()
                d_in = d_out = host_in = host_out = timer = stream = None
        return result, metrics
