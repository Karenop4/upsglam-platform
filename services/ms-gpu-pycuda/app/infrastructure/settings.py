"""
Capa: Infrastructure (Configuration)
Responsabilidad: Leer y validar las variables de entorno del servicio GPU
  (definidas en docker-compose.yml / .env.example).
Regla de Dependencia: Solo librería estándar. Lo consume main.py para ensamblar
  los adaptadores.
"""
from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

_APP_DIR = Path(__file__).resolve().parents[1]


def _int(name: str, default: int, minimum: int = 0) -> int:
    raw = os.getenv(name, str(default))
    try:
        value = int(raw)
    except ValueError:
        raise ValueError(f"{name} debe ser entero (valor: {raw!r}).") from None
    if value < minimum:
        raise ValueError(f"{name} debe ser >= {minimum} (valor: {value}).")
    return value


@dataclass(frozen=True)
class Settings:
    device_index: int
    max_concurrent_tasks: int
    max_queue_size: int
    task_timeout_seconds: int
    max_image_width: int
    max_image_height: int
    max_file_bytes: int
    temp_result_ttl_seconds: int
    temp_result_max_bytes: int
    kernels_dir: Path
    assets_dir: Path

    @staticmethod
    def from_env() -> "Settings":
        return Settings(
            device_index=_int("GPU_DEVICE_INDEX", 0),
            max_concurrent_tasks=_int("GPU_MAX_CONCURRENT_TASKS", 4, 1),
            max_queue_size=_int("GPU_QUEUE_MAX_SIZE", 16, 0),
            task_timeout_seconds=_int("GPU_TASK_TIMEOUT_SECONDS", 15, 1),
            max_image_width=_int("GPU_MAX_IMAGE_WIDTH", 4096, 1),
            max_image_height=_int("GPU_MAX_IMAGE_HEIGHT", 4096, 1),
            max_file_bytes=_int("GPU_MAX_FILE_SIZE_MB", 10, 1) * 1024 * 1024,
            temp_result_ttl_seconds=_int("GPU_TEMP_RESULT_TTL_SECONDS", 300, 1),
            temp_result_max_bytes=_int("GPU_TEMP_RESULT_MAX_MB", 512, 16) * 1024 * 1024,
            kernels_dir=_APP_DIR / "infrastructure" / "cuda" / "kernels",
            assets_dir=_APP_DIR.parent / "assets",
        )
