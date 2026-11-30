"""
Capa: Application (Concurrency Control Policy)
Responsabilidad: Política explícita de atención a solicitudes simultáneas:
  - Hasta `max_concurrent_tasks` solicitudes usan la GPU a la vez (cada una en
    su propio stream CUDA; ver kernel_executor.py).
  - Las siguientes esperan en una cola FIFO acotada de `max_queue_size`.
  - Si la cola está llena -> QueueCapacityExceededError inmediato (HTTP 429).
  - Si una solicitud espera más de `queue_timeout_seconds` -> QueueTimeoutError
    (HTTP 503). Se mide el tiempo real de espera (queue_wait_ms).
Regla de Dependencia: Solo depende de la librería estándar (asyncio) y de
  excepciones de Domain. Tiene prohibido acoplarse a FastAPI o directamente a
  llamadas de bajo nivel de PyCUDA.

Nota de implementación: no se usa asyncio.wait_for(semaphore.acquire()) porque,
si el timeout coincide con la adquisición, puede perderse un permiso. La cola de
futures propia garantiza que cada permiso se entrega o se devuelve exactamente
una vez. Todo el estado se toca solo desde el event loop (un único worker de
uvicorn), por lo que no requiere locks.
"""
from __future__ import annotations

import asyncio
import time
from collections import deque
from contextlib import asynccontextmanager
from typing import AsyncIterator, Deque

from app.domain.exceptions import QueueCapacityExceededError, QueueTimeoutError


class ConcurrencyManager:
    """Semáforo justo (FIFO) con cola acotada y timeout de espera."""

    def __init__(self, max_concurrent_tasks: int, max_queue_size: int, queue_timeout_seconds: float = 15.0) -> None:
        if max_concurrent_tasks < 1 or max_queue_size < 0 or queue_timeout_seconds <= 0:
            raise ValueError("Configuración de concurrencia inválida.")
        self.max_concurrent_tasks = max_concurrent_tasks
        self.max_queue_size = max_queue_size
        self.queue_timeout_seconds = queue_timeout_seconds
        self._active = 0
        self._waiters: Deque[asyncio.Future] = deque()
        self.rejected_total = 0
        self.timed_out_total = 0
        self.completed_total = 0

    # ----------------------------------------------------------------- estado
    @property
    def active(self) -> int:
        return self._active

    @property
    def queued(self) -> int:
        return sum(1 for f in self._waiters if not f.done())

    def snapshot(self) -> dict:
        return {
            "maxConcurrentTasks": self.max_concurrent_tasks,
            "maxQueueSize": self.max_queue_size,
            "queueTimeoutSeconds": self.queue_timeout_seconds,
            "active": self._active,
            "queued": self.queued,
            "completedTotal": self.completed_total,
            "rejectedTotal": self.rejected_total,
            "timedOutTotal": self.timed_out_total,
        }

    # -------------------------------------------------------------- permisos
    async def acquire(self) -> float:
        """Obtiene un permiso de GPU. Devuelve los ms esperados en cola."""
        start = time.perf_counter()
        if self._active < self.max_concurrent_tasks and self.queued == 0:
            self._active += 1
            return 0.0
        if self.queued >= self.max_queue_size:
            self.rejected_total += 1
            raise QueueCapacityExceededError(
                f"Cola de GPU llena ({self.max_queue_size} en espera, {self._active} en ejecución)."
            )

        loop = asyncio.get_running_loop()
        fut: asyncio.Future = loop.create_future()
        self._waiters.append(fut)
        timer = loop.call_later(self.queue_timeout_seconds, self._expire, fut)
        try:
            await fut
        except asyncio.CancelledError:
            # El cliente se fue. Si el permiso ya nos fue entregado, se devuelve.
            if fut.done() and not fut.cancelled() and fut.exception() is None:
                self.release(completed=False)
            self._discard(fut)
            raise
        finally:
            timer.cancel()
        return (time.perf_counter() - start) * 1000.0

    def release(self, completed: bool = True) -> None:
        if completed:
            self.completed_total += 1
        while self._waiters:
            fut = self._waiters.popleft()
            if not fut.done():
                fut.set_result(None)  # el permiso pasa directo al siguiente (active no cambia)
                return
        self._active -= 1

    @asynccontextmanager
    async def slot(self) -> AsyncIterator[float]:
        """`async with manager.slot() as queue_wait_ms:` -> libera siempre al salir."""
        wait_ms = await self.acquire()
        ok = False
        try:
            yield wait_ms
            ok = True
        finally:
            self.release(completed=ok)

    # --------------------------------------------------------------- interno
    def _expire(self, fut: asyncio.Future) -> None:
        if not fut.done():
            self.timed_out_total += 1
            self._discard(fut)
            fut.set_exception(
                QueueTimeoutError(f"La solicitud esperó más de {self.queue_timeout_seconds:g} s en la cola de GPU.")
            )

    def _discard(self, fut: asyncio.Future) -> None:
        try:
            self._waiters.remove(fut)
        except ValueError:
            pass
