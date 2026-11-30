"""
Capa: Infrastructure (Temporary Result Store Adapter)
Responsabilidad: Almacenamiento temporal acotado (con TTL y limpieza automática)
  de las imágenes procesadas en GPU mientras ms-processing las transfiere a
  Supabase Storage, evitando fugas de memoria o disco en el contenedor GPU.
Regla de Dependencia: Es invocado desde la capa Application
  (ImageProcessorUseCase) o el endpoint de descarga interna en routes.py.
  Prohibido persistir imágenes de forma permanente fuera de Supabase Storage.

Política:
- En memoria (no toca disco). Clave = request_id (UUID ya validado).
- Expira tras `ttl_seconds`; además, si se supera `max_total_bytes` se
  descartan primero los resultados más antiguos (y se registra en el log).
- Un resultado expirado o descartado no reaparece: GET devuelve 404 y
  ms-processing marca la solicitud como FAILED (nunca como exitosa).
- Solo se usa desde el event loop (un único worker), sin locks.
"""
from __future__ import annotations

import logging
import time
from collections import OrderedDict
from dataclasses import dataclass
from typing import Callable, Optional, Tuple

from app.domain.exceptions import ResultNotFoundError

log = logging.getLogger("upsglam.gpu")


@dataclass(frozen=True)
class _Entry:
    data: bytes
    content_type: str
    expires_at: float


class TempResultStore:
    """Almacén temporal con TTL para resultados de procesamiento GPU."""

    def __init__(self, ttl_seconds: int = 300, max_total_bytes: int = 512 * 1024 * 1024,
                 clock: Callable[[], float] = time.monotonic) -> None:
        self.ttl_seconds = ttl_seconds
        self.max_total_bytes = max_total_bytes
        self._clock = clock
        self._entries: "OrderedDict[str, _Entry]" = OrderedDict()
        self._total_bytes = 0

    def put(self, request_id: str, data: bytes, content_type: str) -> None:
        self.purge_expired()
        if len(data) > self.max_total_bytes:
            raise ValueError("El resultado excede la capacidad del almacén temporal.")
        self._remove(request_id)
        while self._entries and self._total_bytes + len(data) > self.max_total_bytes:
            evicted_id, evicted = self._entries.popitem(last=False)
            self._total_bytes -= len(evicted.data)
            log.warning("RESULT_EVICTED request_id=%s reason=capacity", evicted_id)
        self._entries[request_id] = _Entry(data, content_type, self._clock() + self.ttl_seconds)
        self._total_bytes += len(data)

    def get(self, request_id: str) -> Tuple[bytes, str]:
        entry = self._entries.get(request_id)
        if entry is None or entry.expires_at <= self._clock():
            self._remove(request_id)
            raise ResultNotFoundError("El resultado no existe o expiró.")
        return entry.data, entry.content_type

    def delete(self, request_id: str) -> None:
        self._remove(request_id)

    def purge_expired(self) -> int:
        now = self._clock()
        expired = [rid for rid, e in self._entries.items() if e.expires_at <= now]
        for rid in expired:
            self._remove(rid)
        return len(expired)

    def snapshot(self) -> dict:
        return {"entries": len(self._entries), "totalBytes": self._total_bytes,
                "maxTotalBytes": self.max_total_bytes, "ttlSeconds": self.ttl_seconds}

    def _remove(self, request_id: str) -> Optional[_Entry]:
        entry = self._entries.pop(request_id, None)
        if entry is not None:
            self._total_bytes -= len(entry.data)
        return entry
