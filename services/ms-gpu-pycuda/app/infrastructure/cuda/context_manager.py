"""
Capa: Infrastructure (CUDA Hardware Adapter)
Responsabilidad: Inicialización y gestión segura del contexto CUDA y memoria
  GPU; diagnostica claramente si falta GPU (prohibido fallback silencioso a CPU).
Regla de Dependencia: Puede importar pycuda.driver y lanzar GpuUnavailableError
  de la capa Domain si el hardware NVIDIA no está presente o falla el contexto.
  Prohibido simular ejecución en CPU con NumPy/OpenCV si falla CUDA.

Modelo de contexto: se crea UN contexto primario para el dispositivo al
arrancar. Los hilos del pool GPU lo hacen "current" con `with ctx.activate():`
(push/pop). El driver CUDA permite que un mismo contexto sea current en varios
hilos a la vez; cada solicitud usa su propio stream para no serializarse en el
stream por defecto.
"""
from __future__ import annotations

import logging
import threading
from contextlib import contextmanager
from typing import Iterator, Optional

from app.domain.exceptions import GpuUnavailableError

log = logging.getLogger("upsglam.gpu")

try:  # La ausencia de PyCUDA también es un diagnóstico explícito, no un fallback.
    import pycuda.driver as cuda
except Exception as exc:  # pragma: no cover - depende del entorno
    cuda = None
    _IMPORT_ERROR: Optional[str] = f"{type(exc).__name__}: {exc}"
else:
    _IMPORT_ERROR = None


class CudaContextManager:
    """Administración explícita de contexto PyCUDA y diagnóstico de GPU."""

    def __init__(self, device_index: int = 0) -> None:
        self.device_index = device_index
        self._device = None
        self._context = None
        self._error: Optional[str] = None
        self._lock = threading.Lock()

    # ------------------------------------------------------------ ciclo de vida
    def initialize(self) -> None:
        """Crea el contexto. No lanza: guarda el diagnóstico para /health (503)."""
        if cuda is None:
            self._error = f"PyCUDA no disponible ({_IMPORT_ERROR})."
            log.error("CUDA_INIT_FAILED %s", self._error)
            return
        try:
            cuda.init()
            count = cuda.Device.count()
            if count == 0:
                raise RuntimeError("No se detectó ningún dispositivo NVIDIA (Device.count() == 0).")
            if self.device_index >= count:
                raise RuntimeError(f"GPU_DEVICE_INDEX={self.device_index} pero solo hay {count} dispositivo(s).")
            self._device = cuda.Device(self.device_index)
            self._context = self._device.retain_primary_context()
            self._error = None
            info = self.diagnostics()
            log.info("CUDA_INIT_OK device=%r cc=%s vram_total_mb=%s driver=%s",
                     info["deviceName"], info["computeCapability"], info["memoryTotalMb"], info["driverVersion"])
        except Exception as exc:
            self._device = None
            self._context = None
            self._error = (
                f"No se pudo inicializar CUDA: {exc}. Verifique el driver NVIDIA en el host, "
                "NVIDIA Container Toolkit y `deploy.resources.reservations.devices` en docker-compose."
            )
            log.error("CUDA_INIT_FAILED %s", self._error)

    def shutdown(self) -> None:
        if self._context is not None:
            try:
                self._context.push()
                self._context.synchronize()
                self._context.pop()
                self._context.detach()
            except Exception:  # pragma: no cover
                log.exception("CUDA_SHUTDOWN_ERROR")
            self._context = None

    # ------------------------------------------------------------------- estado
    @property
    def available(self) -> bool:
        return self._context is not None

    @property
    def error(self) -> Optional[str]:
        return self._error

    @property
    def device_name(self) -> Optional[str]:
        return self._device.name() if self._device is not None else None

    def ensure_available(self) -> None:
        if not self.available:
            raise GpuUnavailableError(self._error or "Contexto CUDA no inicializado.")

    @contextmanager
    def activate(self) -> Iterator[None]:
        """Hace current el contexto en el hilo actual durante el bloque."""
        self.ensure_available()
        self._context.push()
        try:
            yield
        finally:
            cuda.Context.pop()

    def diagnostics(self) -> dict:
        if not self.available:
            return {"status": "DOWN", "error": self._error}
        with self._lock, self.activate():
            free, total = cuda.mem_get_info()
        major, minor = self._device.compute_capability()
        return {
            "status": "UP",
            "deviceIndex": self.device_index,
            "deviceName": self._device.name(),
            "computeCapability": f"{major}.{minor}",
            "multiprocessors": self._device.get_attribute(cuda.device_attribute.MULTIPROCESSOR_COUNT),
            "maxThreadsPerBlock": self._device.get_attribute(cuda.device_attribute.MAX_THREADS_PER_BLOCK),
            "memoryTotalMb": round(total / 1024 / 1024),
            "memoryFreeMb": round(free / 1024 / 1024),
            "driverVersion": cuda.get_driver_version(),
            "cudaVersion": ".".join(map(str, cuda.get_version())),
        }
