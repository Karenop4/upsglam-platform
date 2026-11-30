"""
Capa: Infrastructure (CUDA Profiling Adapter)
Responsabilidad: Medición precisa de tiempo de ejecución en GPU usando eventos
  CUDA (pycuda.driver.Event) con sincronización explícita.
Regla de Dependencia: Utiliza pycuda.driver.Event para registrar marcas de
  tiempo reales en el stream de la GPU (record(stream), synchronize(),
  time_till()). Prohibido usar time.time() de CPU para simular tiempos de kernel.

Uso: se registran marcas en el MISMO stream de la solicitud, en orden:
    timer.mark("start"); H2D; timer.mark("h2d"); kernel; timer.mark("kernel");
    D2H; timer.mark("d2h"); timer.synchronize()
    timer.elapsed_ms("h2d", "kernel")  -> tiempo solo del kernel
"""
from __future__ import annotations

from typing import Dict

import pycuda.driver as cuda


class CudaEventTimer:
    """Temporizador de hardware GPU basado en pycuda.driver.Event."""

    def __init__(self, stream: "cuda.Stream") -> None:
        self._stream = stream
        self._events: Dict[str, cuda.Event] = {}
        self._last: str = ""

    def mark(self, name: str) -> None:
        event = cuda.Event()
        event.record(self._stream)
        self._events[name] = event
        self._last = name

    def synchronize(self) -> None:
        """Bloquea hasta que la última marca se completó en la GPU."""
        if self._last:
            self._events[self._last].synchronize()

    def elapsed_ms(self, start: str, end: str) -> float:
        return self._events[start].time_till(self._events[end])

    def release(self) -> None:
        """Libera los eventos mientras el contexto CUDA sigue activo en este hilo."""
        self._events.clear()
        self._last = ""
