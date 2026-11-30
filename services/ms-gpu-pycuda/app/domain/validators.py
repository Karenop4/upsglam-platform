"""
Capa: Domain (Input & Image Validation Rules)
Responsabilidad: Validadores puros de dominio para verificar firma/cabecera real
  de imagen (magic bytes JPEG/PNG/WEBP), tamaño en bytes y límites de
  dimensiones (ancho y alto máximos permitidos en GPU). La validación de filtro
  y parámetros vive en application/filter_registry.py (fuente única de verdad
  de los 6 filtros).
Regla de Dependencia: CERO dependencias de FastAPI, PyCUDA, Pillow o librerías
  de infraestructura. Lanza excepciones de domain.exceptions cuando la
  validación falla.
"""
import uuid

from app.domain.exceptions import (
    ImageDimensionsError,
    ImageTooLargeBytesError,
    InvalidImageFormatError,
    InvalidParametersError,
)

_PNG = b"\x89PNG\r\n\x1a\n"
_JPEG = b"\xff\xd8\xff"


def detect_image_format(raw_bytes: bytes) -> str:
    """Devuelve "PNG" | "JPEG" | "WEBP" según los magic bytes (no la extensión)."""
    if not raw_bytes or len(raw_bytes) < 12:
        raise InvalidImageFormatError("Archivo vacío o cabecera binaria truncada.")
    if raw_bytes.startswith(_PNG):
        return "PNG"
    if raw_bytes.startswith(_JPEG):
        return "JPEG"
    if raw_bytes[0:4] == b"RIFF" and raw_bytes[8:12] == b"WEBP":
        return "WEBP"
    raise InvalidImageFormatError("El contenido no es una imagen JPEG, PNG o WEBP válida.")


def validate_magic_bytes(raw_bytes: bytes) -> None:
    """Verifica que los primeros bytes correspondan a una cabecera real PNG, JPEG o WEBP."""
    detect_image_format(raw_bytes)


def validate_file_size(size_bytes: int, max_bytes: int) -> None:
    if size_bytes > max_bytes:
        raise ImageTooLargeBytesError(
            f"El archivo supera el máximo permitido de {max_bytes // (1024 * 1024)} MB."
        )


def validate_dimensions(width: int, height: int, max_width: int = 4096, max_height: int = 4096) -> None:
    """Verifica que las dimensiones reales estén dentro de los límites seguros de VRAM."""
    if width <= 0 or height <= 0 or width > max_width or height > max_height:
        raise ImageDimensionsError(
            f"Dimensiones {width}x{height} fuera del rango permitido (máx. {max_width}x{max_height})."
        )


def validate_request_id(value: str, field: str = "X-Request-Id") -> str:
    """UUID estricto en forma canónica (es clave de TempResultStore y aparece en logs)."""
    try:
        parsed = uuid.UUID(value)
    except (ValueError, TypeError, AttributeError):
        raise InvalidParametersError(f"{field} debe ser un UUID válido.") from None
    canonical = str(parsed)
    if value.lower() != canonical:
        raise InvalidParametersError(f"{field} debe ser un UUID en formato canónico.")
    return canonical
