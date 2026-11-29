"""
Capa: Application (Use Case)
Responsabilidad: Caso de uso principal que valida entradas, coordina el
  semáforo/cola de concurrencia, invoca el kernel correspondiente y empaqueta
  métricas.
Regla de Dependencia: Puede comunicarse con la capa Domain (entities.py,
  exceptions.py), con ConcurrencyManager, con el registro de filtros
  (filter_registry.py) y con abstracciones inyectadas de ejecución de kernels
  (KernelExecutorPort) e I/O de imagen. Tiene prohibido importar objetos HTTP
  de FastAPI (Request, Response, HTTPException) y PyCUDA.

Los kernels NO se registran aquí: se declaran en filter_registry.py. Este caso
de uso solo resuelve FilterSpec + parámetros y delega el lanzamiento al
ejecutor CUDA inyectado.
"""
from __future__ import annotations

from typing import Mapping, Protocol, Tuple

from app.application.concurrency_manager import ConcurrencyManager
from app.application.filter_registry import (
    FilterSpec,
    Number,
    build_kernel_args,
    resolve_parameters,
)
from app.domain.entities import FilterParameters, GpuMetrics


class KernelExecutorPort(Protocol):
    """Puerto implementado en Infrastructure (PyCUDA) para lanzar un FilterSpec.

    `pixels` es la imagen RGB uint8 HWC (un ndarray en la implementación real,
    tipado como objeto para no acoplar Application a NumPy). Debe devolver la
    imagen resultante y las métricas medidas con eventos CUDA.
    """

    def execute(
        self,
        spec: FilterSpec,
        pixels: object,
        kernel_args: Tuple[Tuple[str, Number], ...],
    ) -> Tuple[object, GpuMetrics]:
        ...


class ImageProcessorUseCase:
    """Orquestador de procesamiento paralelo en GPU."""

    def __init__(
        self,
        concurrency_manager: ConcurrencyManager,
        kernel_executor: KernelExecutorPort,
    ) -> None:
        self._concurrency_manager = concurrency_manager
        self._kernel_executor = kernel_executor

    @staticmethod
    def prepare(params: FilterParameters) -> Tuple[FilterSpec, Mapping[str, Number], Tuple[Tuple[str, Number], ...]]:
        """Valida filtro + parámetros (antes de tocar la GPU) y arma los argumentos del kernel."""
        spec, resolved = resolve_parameters(params)
        return spec, resolved, build_kernel_args(spec, resolved)
