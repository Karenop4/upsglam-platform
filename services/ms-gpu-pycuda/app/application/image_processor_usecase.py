"""
Capa: Application (Use Case)
Responsabilidad: Caso de uso principal que valida entradas, coordina el
  semáforo/cola de concurrencia, invoca el kernel correspondiente y empaqueta
  métricas.
Regla de Dependencia: Puede comunicarse con la capa Domain (entities.py,
  exceptions.py, validators.py), con ConcurrencyManager, con el registro de
  filtros (filter_registry.py) y con abstracciones inyectadas (puertos
  KernelExecutorPort, ImageCodecPort, ResultStorePort). Tiene prohibido
  importar objetos HTTP de FastAPI y PyCUDA.

Orden del flujo (todo lo barato antes de ocupar la GPU):
  1. filtro + parámetros (filter_registry)      -> 400 sin tocar nada
  2. tamaño en bytes y magic bytes              -> 413 / 400
  3. decodificación + dimensiones (hilo CPU)    -> 400
  4. permiso de GPU (ConcurrencyManager)        -> 429 / 503
  5. kernel en GPU (pool de hilos dedicado)     -> métricas reales
  6. codificación PNG + TempResultStore

Los kernels NO se registran aquí: se declaran en filter_registry.py.
"""
from __future__ import annotations

import asyncio
import logging
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, replace
from typing import Mapping, Optional, Protocol, Tuple

from app.application.concurrency_manager import ConcurrencyManager
from app.application.filter_registry import (
    FilterSpec,
    Number,
    build_kernel_args,
    resolve_parameters,
)
from app.domain.entities import FilterParameters, GpuMetrics
from app.domain.exceptions import DomainError, GpuProcessingError
from app.domain.validators import validate_file_size, validate_magic_bytes

log = logging.getLogger("upsglam.gpu")


# --------------------------------------------------------------------- puertos
@dataclass(frozen=True)
class DecodedImage:
    pixels: object          # ndarray HxWx3 uint8 en la implementación real
    width: int
    height: int
    source_format: str


class ImageCodecPort(Protocol):
    def decode(self, raw_bytes: bytes) -> DecodedImage: ...

    def encode_png(self, pixels: object) -> bytes: ...


class KernelExecutorPort(Protocol):
    """Implementado en Infrastructure (PyCUDA). Bloqueante: se invoca en un hilo."""

    def execute(
        self,
        spec: FilterSpec,
        pixels: object,
        kernel_args: Tuple[Tuple[str, Number], ...],
    ) -> Tuple[object, GpuMetrics]: ...


class ResultStorePort(Protocol):
    def put(self, request_id: str, data: bytes, content_type: str) -> None: ...


@dataclass(frozen=True)
class ProcessOutcome:
    request_id: str
    filter_code: str
    parameters: Mapping[str, Number]
    metrics: GpuMetrics
    content_type: str
    width: int
    height: int
    size_bytes: int


# ------------------------------------------------------------------ caso de uso
class ImageProcessorUseCase:
    """Orquestador de procesamiento paralelo en GPU."""

    def __init__(
        self,
        concurrency_manager: ConcurrencyManager,
        kernel_executor: KernelExecutorPort,
        image_codec: ImageCodecPort,
        result_store: ResultStorePort,
        max_file_bytes: int,
        gpu_pool: Optional[ThreadPoolExecutor] = None,
    ) -> None:
        self._concurrency_manager = concurrency_manager
        self._kernel_executor = kernel_executor
        self._codec = image_codec
        self._store = result_store
        self._max_file_bytes = max_file_bytes
        # Un hilo por permiso: nunca hay más hilos GPU que solicitudes admitidas.
        self._gpu_pool = gpu_pool or ThreadPoolExecutor(
            max_workers=concurrency_manager.max_concurrent_tasks, thread_name_prefix="gpu"
        )

    def shutdown(self) -> None:
        self._gpu_pool.shutdown(wait=True)

    @staticmethod
    def prepare(params: FilterParameters) -> Tuple[FilterSpec, Mapping[str, Number], Tuple[Tuple[str, Number], ...]]:
        """Valida filtro + parámetros (antes de tocar la GPU) y arma los argumentos del kernel."""
        spec, resolved = resolve_parameters(params)
        return spec, resolved, build_kernel_args(spec, resolved)

    async def process(self, request_id: str, user_id: str, raw_bytes: bytes, params: FilterParameters) -> ProcessOutcome:
        ctx = f"request_id={request_id} user_id={user_id} filter={params.filter_type!r:.40}"
        stage = "VALIDATION"
        try:
            spec, resolved, kernel_args = self.prepare(params)
            validate_file_size(len(raw_bytes), self._max_file_bytes)
            validate_magic_bytes(raw_bytes)
            image = await asyncio.to_thread(self._codec.decode, raw_bytes)

            stage = "QUEUE"
            log.info("GPU_QUEUED %s size=%dx%d active=%d queued=%d", ctx, image.width, image.height,
                     self._concurrency_manager.active, self._concurrency_manager.queued)
            async with self._concurrency_manager.slot() as queue_wait_ms:
                stage = "GPU"
                loop = asyncio.get_running_loop()
                output, metrics = await loop.run_in_executor(
                    self._gpu_pool, self._kernel_executor.execute, spec, image.pixels, kernel_args
                )
            metrics = replace(metrics, queue_wait_ms=queue_wait_ms)

            stage = "ENCODE"
            png = await asyncio.to_thread(self._codec.encode_png, output)
            self._store.put(request_id, png, "image/png")
        except DomainError as exc:
            launched = isinstance(exc, GpuProcessingError) and exc.launched
            log.warning("GPU_FAILED %s stage=%s error_code=%s launched=%s message=%s",
                        ctx, stage, exc.error_code, launched, exc)
            raise
        except Exception as exc:  # error inesperado: nunca se reporta como éxito
            log.exception("GPU_FAILED %s stage=%s error_code=GPU_PROCESSING_FAILED", ctx, stage)
            raise GpuProcessingError(f"Error interno en la etapa {stage}.", launched=stage in ("GPU", "ENCODE")) from exc

        log.info(
            "GPU_COMPLETED %s function=%s size=%dx%d block=%s grid=%s threads=%d kernel_ms=%.4f "
            "transfer_ms=%.4f queue_ms=%.3f device=%r",
            ctx, spec.function_name, metrics.width, metrics.height, metrics.block_dim, metrics.grid_dim,
            metrics.total_threads, metrics.kernel_time_ms, metrics.transfer_time_ms or 0.0,
            metrics.queue_wait_ms or 0.0, metrics.device_name,
        )
        return ProcessOutcome(
            request_id=request_id,
            filter_code=spec.code,
            parameters=dict(resolved),
            metrics=metrics,
            content_type="image/png",
            width=image.width,
            height=image.height,
            size_bytes=len(png),
        )
