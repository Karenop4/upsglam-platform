"""
Capa: Testing (Unit) - Validación de entradas e I/O de imagen (sin GPU).
"""
import io
import unittest

import numpy as np
from PIL import Image

from app.domain.exceptions import (
    ImageDimensionsError,
    ImageTooLargeBytesError,
    InvalidImageFormatError,
    InvalidParametersError,
)
from app.domain.validators import detect_image_format, validate_file_size, validate_request_id
from app.infrastructure.imaging.image_io import ImageIOAdapter


def encode(img: Image.Image, fmt: str) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format=fmt)
    return buf.getvalue()


class ValidatorsTest(unittest.TestCase):
    def test_detects_real_formats(self):
        img = Image.new("RGB", (8, 8))
        for fmt in ("PNG", "JPEG", "WEBP"):
            self.assertEqual(detect_image_format(encode(img, fmt)), fmt)

    def test_rejects_non_images(self):
        samples = (b"", b"hola", b"%PDF-1.7 " + b"0" * 20, encode(Image.new("RGB", (8, 8)), "GIF"))
        for raw in samples:
            with self.subTest(raw=raw[:8]), self.assertRaises(InvalidImageFormatError):
                detect_image_format(raw)

    def test_file_size(self):
        validate_file_size(10, 10)
        with self.assertRaises(ImageTooLargeBytesError):
            validate_file_size(11, 10)

    def test_request_id(self):
        rid = "3f6c1b9e-6a51-4c1e-9d0f-2f8f1c7d2b10"
        self.assertEqual(validate_request_id(rid.upper()), rid)
        for bad in ("../../etc/passwd", "123", "", "3f6c1b9e6a514c1e9d0f2f8f1c7d2b10", "{%s}" % rid):
            with self.subTest(bad=bad), self.assertRaises(InvalidParametersError):
                validate_request_id(bad)


class ImageIOAdapterTest(unittest.TestCase):
    def setUp(self):
        self.io = ImageIOAdapter(max_width=64, max_height=64)

    def test_decodes_to_rgb_uint8(self):
        for mode in ("RGB", "RGBA", "L", "P"):
            with self.subTest(mode=mode):
                decoded = self.io.decode(encode(Image.new(mode, (10, 6)), "PNG"))
                self.assertEqual(decoded.pixels.shape, (6, 10, 3))
                self.assertEqual(decoded.pixels.dtype, np.uint8)
                self.assertTrue(decoded.pixels.flags["C_CONTIGUOUS"])

    def test_rejects_too_large_dimensions(self):
        with self.assertRaises(ImageDimensionsError):
            self.io.decode(encode(Image.new("RGB", (65, 10)), "PNG"))

    def test_rejects_truncated_image(self):
        raw = encode(Image.new("RGB", (32, 32), "red"), "PNG")
        with self.assertRaises(InvalidImageFormatError):
            self.io.decode(raw[: len(raw) // 2])

    def test_png_roundtrip_is_lossless(self):
        pixels = np.random.default_rng(1).integers(0, 256, (7, 9, 3), dtype=np.uint8)
        decoded = self.io.decode(self.io.encode_png(pixels))
        np.testing.assert_array_equal(decoded.pixels, pixels)


if __name__ == "__main__":
    unittest.main()
