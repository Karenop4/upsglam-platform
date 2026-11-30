"""
Capa: Infrastructure (Application Entrypoint & Dependency Injection)
Responsabilidad: Punto de entrada FastAPI, inyección de dependencias y ciclo de
  vida del contexto CUDA.
Regla de Dependencia: Ensambla los adaptadores de Infrastructure
  (CudaContextManager, PyCudaKernelExecutor, ImageIOAdapter, TempResultStore,
  routes) con los casos de uso de Application (ImageProcessorUseCase,
  ConcurrencyManager). Es el único punto de arranque del microservicio Python.

Debe ejecutarse con UN solo worker de uvicorn: el contexto CUDA, la cola de
concurrencia y el almacén temporal viven en memoria de este proceso.
"""
from __future__ import annotations

import asyncio
import logging
import os
from contextlib import asynccontextmanager
from dataclasses import dataclass

from fastapi import FastAPI

from app.application.concurrency_manager import ConcurrencyManager
from app.application.filter_registry import FILTER_REGISTRY
from app.application.image_processor_usecase import ImageProcessorUseCase
from app.infrastructure.api.routes import register_error_handlers, router as api_router
from app.infrastructure.cuda.context_manager import CudaContextManager
from app.infrastructure.cuda.kernel_executor import PyCudaKernelExecutor
from app.infrastructure.imaging.image_io import ImageIOAdapter
from app.infrastructure.settings import Settings
from app.infrastructure.storage.temp_result_store import TempResultStore

logging.basicConfig(
    level=os.getenv("LOG_LEVEL", "INFO").upper(),
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)
log = logging.getLogger("upsglam.gpu")


@dataclass
class Container:
    settings: Settings
    context: CudaContextManager
    executor: PyCudaKernelExecutor
    concurrency: ConcurrencyManager
    store: TempResultStore
    usecase: ImageProcessorUseCase


def build_container(settings: Settings) -> Container:
    context = CudaContextManager(settings.device_index)
    context.initialize()
    executor = PyCudaKernelExecutor(context, settings.kernels_dir, settings.assets_dir)
    executor.warm_up(FILTER_REGISTRY.values())
    concurrency = ConcurrencyManager(settings.max_concurrent_tasks, settings.max_queue_size,
                                     settings.task_timeout_seconds)
    store = TempResultStore(settings.temp_result_ttl_seconds, settings.temp_result_max_bytes)
    usecase = ImageProcessorUseCase(
        concurrency_manager=concurrency,
        kernel_executor=executor,
        image_codec=ImageIOAdapter(settings.max_image_width, settings.max_image_height),
        result_store=store,
        max_file_bytes=settings.max_file_bytes,
    )
    return Container(settings, context, executor, concurrency, store, usecase)


async def _purge_loop(store: TempResultStore) -> None:
    while True:
        await asyncio.sleep(30)
        removed = store.purge_expired()
        if removed:
            log.info("RESULTS_PURGED count=%d", removed)


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = Settings.from_env()
    container = build_container(settings)
    app.state.container = container
    log.info("SERVICE_READY gpu_available=%s max_concurrent=%d queue=%d timeout_s=%d",
             container.context.available, settings.max_concurrent_tasks,
             settings.max_queue_size, settings.task_timeout_seconds)
    purge = asyncio.create_task(_purge_loop(container.store))
    try:
        yield
    finally:
        purge.cancel()
        container.usecase.shutdown()
        container.context.shutdown()


app = FastAPI(
    title="UPSGlam GPU PyCUDA Service",
    version="1.0.0",
    lifespan=lifespan,
    # Servicio interno: el contrato vive en docs/architecture/openapi.yaml.
    docs_url=None, redoc_url=None, openapi_url=None,
)
register_error_handlers(app)
# Prefijo alineado con docs/architecture/openapi.yaml (/internal/gpu/*).
app.include_router(api_router, prefix="/internal/gpu")
