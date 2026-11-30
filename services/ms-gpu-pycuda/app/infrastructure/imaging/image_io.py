"""
Capa: Infrastructure (Image I/O Adapter)
Responsabilidad: Lectura, validación de cabecera real, conversión a arrays NumPy
  y escritura de imagen resultante (solo I/O, nunca aplica filtros).
Regla de Dependencia: Puede utilizar Pillow/NumPy para decodificar/codificar
  bytes y lanzar errores de la capa Domain si el contenido no corresponde a una
  imagen válida. Tiene estrictamente prohibido aplicar filtros o
  transformaciones de imagen en CPU.

Decisiones:
- Solo se habilitan los decodificadores PNG/JPEG/WEBP (`formats=`), así un
  archivo con otra cabecera nunca llega a un decodificador exótico.
- Las dimensiones se validan con la cabecera ANTES de decodificar los píxeles
  (protección frente a "decompression bombs").
- Se normaliza a RGB uint8 HxWx3 (canales = 3 para todos los kernels). La
  orientación EXIF se aplica como parte de la lectura (es metadato de cómo
  debe leerse la foto del teléfono, no un filtro).
- Las animaciones se procesan solo en su primer fotograma.
- La salida es siempre PNG (sin pérdida) para que las pruebas de corrección
  comparen valores exactos.
"""
from __future__ import annotations

import io
import warnings

import numpy as np
from PIL import Image, ImageOps, UnidentifiedImageError

from app.application.image_processor_usecase import DecodedImage
from app.domain.exceptions import ImageDimensionsError, InvalidImageFormatError
from app.domain.validators import detect_image_format, validate_dimensions

_ALLOWED_FORMATS = ("PNG", "JPEG", "WEBP")


class ImageIOAdapter:
    """Adaptador de entrada/salida y validación de cabeceras de imagen."""

    def __init__(self, max_width: int, max_height: int) -> None:
        self.max_width = max_width
        self.max_height = max_height
        # Límite global de Pillow coherente con los límites del servicio.
        Image.MAX_IMAGE_PIXELS = max_width * max_height

    def decode(self, raw_bytes: bytes) -> DecodedImage:
        declared = detect_image_format(raw_bytes)
        try:
            with warnings.catch_warnings():
                warnings.simplefilter("error", Image.DecompressionBombWarning)
                with Image.open(io.BytesIO(raw_bytes), formats=_ALLOWED_FORMATS) as img:
                    if img.format != declared:
                        raise InvalidImageFormatError("La cabecera no coincide con el contenido de la imagen.")
                    validate_dimensions(img.width, img.height, self.max_width, self.max_height)
                    img.seek(0)
                    oriented = ImageOps.exif_transpose(img)
                    rgb = oriented.convert("RGB")
        except (Image.DecompressionBombError, Image.DecompressionBombWarning):
            raise ImageDimensionsError(
                f"La imagen excede el máximo de {self.max_width}x{self.max_height} píxeles."
            ) from None
        except (InvalidImageFormatError, ImageDimensionsError):
            raise
        except (UnidentifiedImageError, OSError, SyntaxError, ValueError, EOFError):
            raise InvalidImageFormatError("La imagen está corrupta o no se puede decodificar.") from None

        validate_dimensions(rgb.width, rgb.height, self.max_width, self.max_height)
        pixels = np.ascontiguousarray(np.asarray(rgb, dtype=np.uint8))
        return DecodedImage(pixels=pixels, width=rgb.width, height=rgb.height, source_format=declared)

    def encode_png(self, pixels: np.ndarray) -> bytes:
        buffer = io.BytesIO()
        Image.fromarray(pixels, mode="RGB").save(buffer, format="PNG", compress_level=3)
        return buffer.getvalue()
