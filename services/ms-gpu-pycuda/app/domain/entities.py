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
    width: int
    height: int
    block_dim: Tuple[int, int, int]
    grid_dim: Tuple[int, int, int]
    total_threads: int
    kernel_time_ms: float


@dataclass
class ImageTask:
    request_id: str
    parameters: FilterParameters
    status: TaskStatus = TaskStatus.QUEUED
