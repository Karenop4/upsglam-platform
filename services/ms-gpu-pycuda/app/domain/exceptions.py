"""
Capa: Domain
Responsabilidad: Excepciones de dominio del servicio GPU. Cada una declara su
  `error_code` estable (ProcessingErrorCode en docs/architecture/openapi.yaml);
  routes.py traduce el código a HTTP.
Regla de Dependencia: CERO dependencias de FastAPI (HTTPException), PyCUDA o
  frameworks externos. Son lanzadas por Application/Infrastructure y traducidas
  a códigos HTTP únicamente en la capa de Infrastructure (routes.py).
"""
from typing import Optional


class DomainError(Exception):
    """Clase base para errores de dominio del servicio GPU."""

    error_code = "GPU_PROCESSING_FAILED"


class GpuUnavailableError(DomainError):
    """No existe dispositivo NVIDIA/contexto CUDA operativo (HTTP 503)."""

    error_code = "GPU_UNAVAILABLE"


class InvalidImageFormatError(DomainError):
    """El contenido real no es JPEG/PNG/WEBP o está corrupto (HTTP 400)."""

    error_code = "INVALID_IMAGE"


class ImageTooLargeBytesError(DomainError):
    """El archivo supera GPU_MAX_FILE_SIZE_MB (HTTP 413)."""

    error_code = "IMAGE_TOO_LARGE_BYTES"


class ImageDimensionsError(DomainError):
    """Ancho/alto fuera de los límites GPU_MAX_IMAGE_WIDTH/HEIGHT (HTTP 400)."""

    error_code = "IMAGE_TOO_LARGE_DIMENSIONS"


class UnknownFilterError(DomainError):
    """El filterCode no existe en FILTER_REGISTRY (HTTP 400)."""

    error_code = "UNKNOWN_FILTER"


class InvalidParametersError(DomainError):
    """Parámetro no admitido, no numérico o fuera de rango (HTTP 400)."""

    error_code = "INVALID_PARAMETERS"


class QueueCapacityExceededError(DomainError):
    """La cola acotada de la GPU está llena: rechazo inmediato (HTTP 429)."""

    error_code = "GPU_QUEUE_FULL"


class QueueTimeoutError(DomainError):
    """La solicitud esperó más de GPU_TASK_TIMEOUT_SECONDS en cola (HTTP 503)."""

    error_code = "GPU_QUEUE_TIMEOUT"


class GpuProcessingError(DomainError):
    """Fallo CUDA durante o después del lanzamiento del kernel (HTTP 500).

    `launched` indica si el kernel llegó a lanzarse; `metrics` solo se adjunta
    cuando hay mediciones reales (nunca se inventan valores).
    """

    error_code = "GPU_PROCESSING_FAILED"

    def __init__(self, message: str, launched: bool = False, metrics: Optional[object] = None) -> None:
        super().__init__(message)
        self.launched = launched
        self.metrics = metrics


class ResultNotFoundError(DomainError):
    """El resultado temporal no existe o expiró por TTL (HTTP 404)."""

    error_code = "RESULT_NOT_FOUND"
