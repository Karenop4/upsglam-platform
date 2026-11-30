"""
Capa: Domain
Responsabilidad: Dataclasses para ImageTask, FilterParameters, GpuMetrics y
  estados de tarea.
Regla de Dependencia: CERO dependencias de FastAPI, PyCUDA, NumPy o librerías de
  I/O externas. Solo puede importar módulos de la librería estándar de Python
  (dataclasses, enum, typing, uuid).
"""
from dataclasses import dataclass
from enum import Enum
from typing import Optional, Tuple

Dim3 = Tuple[int, int, int]


class TaskStatus(str, Enum):
    QUEUED = "QUEUED"
    PROCESSING = "PROCESSING"
    COMPLETED = "COMPLETED"
    FAILED = "FAILED"


@dataclass(frozen=True)
class FilterParameters:
    """Parámetros tal como llegan del cliente. None = no enviado (se usa el
    valor por defecto del filtro definido en application/filter_registry.py)."""

    filter_type: str
    kernel_size: Optional[int] = None
    intensity: Optional[float] = None


@dataclass(frozen=True)
class GpuMetrics:
    """Mediciones reales de un lanzamiento (eventos CUDA + sincronización).

    total_threads = prod(grid_dim) * prod(block_dim): incluye los hilos que
    caen fuera de la imagen y retornan en el guard de límites.
    """

    width: int
    height: int
    block_dim: Dim3
    grid_dim: Dim3
    total_threads: int
    kernel_time_ms: float
    transfer_time_ms: Optional[float] = None
    queue_wait_ms: Optional[float] = None
    device_name: Optional[str] = None

    def to_dict(self) -> dict:
        def dim(d: Dim3) -> dict:
            return {"x": d[0], "y": d[1], "z": d[2]}

        return {
            "imageWidth": self.width,
            "imageHeight": self.height,
            "blockDim": dim(self.block_dim),
            "gridDim": dim(self.grid_dim),
            "totalThreads": self.total_threads,
            "kernelTimeMs": round(self.kernel_time_ms, 4),
            "transferTimeMs": None if self.transfer_time_ms is None else round(self.transfer_time_ms, 4),
            "queueWaitMs": None if self.queue_wait_ms is None else round(self.queue_wait_ms, 3),
            "deviceName": self.device_name,
        }


@dataclass
class ImageTask:
    request_id: str
    parameters: FilterParameters
    status: TaskStatus = TaskStatus.QUEUED
