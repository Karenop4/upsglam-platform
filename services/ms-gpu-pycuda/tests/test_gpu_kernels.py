"""
Capa: Testing (GPU Integration) - Ejecuta los kernels reales con PyCUDA.
  Se omite automáticamente si no hay GPU NVIDIA / PyCUDA (no hay fallback CPU).
  Las referencias NumPy existen SOLO para validar resultados en pruebas; el
  servicio nunca procesa en CPU.
"""
import asyncio
import tempfile
import unittest
import uuid
from pathlib import Path

import numpy as np
from PIL import Image

from app.application.concurrency_manager import ConcurrencyManager
from app.application.filter_registry import FILTER_REGISTRY, build_launch, pixel_art_cell_size, resolve_parameters
from app.application.image_processor_usecase import ImageProcessorUseCase
from app.domain.entities import FilterParameters
from app.infrastructure.settings import Settings

try:
    from app.infrastructure.cuda.context_manager import CudaContextManager
    from app.infrastructure.cuda.kernel_executor import PyCudaKernelExecutor
    from app.infrastructure.imaging.image_io import ImageIOAdapter
    from app.infrastructure.storage.temp_result_store import TempResultStore

    _CTX = CudaContextManager(0)
    _CTX.initialize()
    GPU_OK = _CTX.available
except Exception:  # pragma: no cover
    GPU_OK = False

PAPER = (251, 231, 184)
INK = (0, 40, 85)


def pixel_art_reference(img: np.ndarray, cells_long_side: int) -> np.ndarray:
    """Misma fórmula entera que pixel_art_kernel.cu: round_half_up(15*media/255)*17."""
    h, w, _ = img.shape
    cell = pixel_art_cell_size(cells_long_side, w, h)
    out = np.empty_like(img)
    for y0 in range(0, h, cell):
        for x0 in range(0, w, cell):
            block = img[y0:y0 + cell, x0:x0 + cell].reshape(-1, 3).astype(np.int64)
            n = block.shape[0]
            level = (30 * block.sum(axis=0) + 255 * n) // (510 * n)
            out[y0:y0 + cell, x0:x0 + cell] = (17 * level).astype(np.uint8)
    return out


def mean_reference(img: np.ndarray, radius: int) -> np.ndarray:
    padded = np.pad(img.astype(np.float32), ((radius, radius), (radius, radius), (0, 0)), mode="edge")
    h, w, c = img.shape
    acc = np.zeros((h, w, c), dtype=np.float32)
    side = 2 * radius + 1
    for dy in range(side):
        for dx in range(side):
            acc += padded[dy:dy + h, dx:dx + w]
    return np.rint(np.clip(acc / float(side * side), 0.0, 255.0)).astype(np.uint8)


def sharpen_reference(img: np.ndarray, intensity: float) -> np.ndarray:
    p = np.pad(img.astype(np.float32), ((1, 1), (1, 1), (0, 0)), mode="edge")
    h, w, _ = img.shape
    center = p[1:1 + h, 1:1 + w]
    neighbors = p[1:1 + h, 0:w] + p[1:1 + h, 2:2 + w] + p[0:h, 1:1 + w] + p[2:2 + h, 1:1 + w]
    res = (1.0 + 4.0 * intensity) * center - intensity * neighbors
    return np.rint(np.clip(res, 0.0, 255.0)).astype(np.uint8)


def laplacian_reference(img: np.ndarray, intensity: float = 1.0) -> np.ndarray:
    p = np.pad(img.astype(np.float32), ((1, 1), (1, 1), (0, 0)), mode="edge")
    h, w, _ = img.shape
    center = p[1:1 + h, 1:1 + w]
    total = np.zeros_like(center)
    for dy in range(3):
        for dx in range(3):
            if dy == 1 and dx == 1:
                continue
            total += p[dy:dy + h, dx:dx + w]
    res = intensity * np.abs(8.0 * center - total)
    return np.rint(np.clip(res, 0.0, 255.0)).astype(np.uint8)


def cyber_neon_reference(img: np.ndarray, shift_px: int, intensity: float) -> np.ndarray:
    h, w, _ = img.shape
    xs = np.arange(w)
    xr = np.clip(xs + shift_px, 0, w - 1)
    xb = np.clip(xs - shift_px, 0, w - 1)
    scan = np.where((np.arange(h) & 3) == 0, 0.88, 1.0).astype(np.float32)[:, None]

    base_r = img[:, xr, 0].astype(np.float32) * 0.72 * scan
    base_g = img[:, :, 1].astype(np.float32) * 0.56 * scan
    base_b = img[:, xb, 2].astype(np.float32) * 0.88 * scan

    luma = (
        0.299 * img[:, :, 0].astype(np.float32)
        + 0.587 * img[:, :, 1].astype(np.float32)
        + 0.114 * img[:, :, 2].astype(np.float32)
    )
    p = np.pad(luma, ((1, 1), (1, 1)), mode="edge")
    tl, tc, tr = p[0:h, 0:w], p[0:h, 1:1 + w], p[0:h, 2:2 + w]
    ml, mr = p[1:1 + h, 0:w], p[1:1 + h, 2:2 + w]
    bl, bc, br = p[2:2 + h, 0:w], p[2:2 + h, 1:1 + w], p[2:2 + h, 2:2 + w]
    gx = (-tl + tr) + (-2.0 * ml + 2.0 * mr) + (-bl + br)
    gy = (-tl - 2.0 * tc - tr) + (bl + 2.0 * bc + br)
    edge = np.minimum(np.sqrt(gx * gx + gy * gy) / 255.0, 1.5) * intensity

    t = 0.5 + 0.5 * np.sin(np.arctan2(gy, gx) + xs.astype(np.float32)[None, :] * 0.01)
    neon_r = t * 255.0
    neon_g = (1.0 - t) * 245.0 + t * 40.0
    neon_b = (1.0 - t) * 255.0 + t * 210.0

    out = np.stack([
        base_r + edge * neon_r,
        base_g + edge * neon_g,
        base_b + edge * neon_b,
    ], axis=-1)
    return np.rint(np.clip(out, 0.0, 255.0)).astype(np.uint8)


def make_executor(assets_dir=None, codes=None):
    settings = Settings.from_env()
    ex = PyCudaKernelExecutor(_CTX, settings.kernels_dir, Path(assets_dir) if assets_dir else settings.assets_dir)
    ex.warm_up([FILTER_REGISTRY[c] for c in codes] if codes else FILTER_REGISTRY.values())
    return ex


@unittest.skipUnless(GPU_OK, "Requiere GPU NVIDIA + PyCUDA")
class GpuKernelTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.executor = make_executor()

    def run_filter(self, code, pixels, executor=None, **params):
        spec, resolved = resolve_parameters(FilterParameters(code, **params))
        return (executor or self.executor).execute(spec, pixels, build_launch(spec, resolved))

    def test_all_kernels_compile(self):
        status = self.executor.filter_status(FILTER_REGISTRY.values())
        self.assertTrue(all(v == "READY" for v in status.values()), status)

    # ------------------------------------------------------------ EXTRA_2
    def test_pixel_art_known_result(self):
        out, _ = self.run_filter("EXTRA_2", np.full((40, 64, 3), 100, np.uint8))
        self.assertTrue((out == 102).all())  # 15*100/255 = 5.88 -> nivel 6 -> 102

    def test_pixel_art_matches_reference_exactly(self):
        rng = np.random.default_rng(42)
        # (alto, ancho), N: incluye celdas de 1 px, celdas > bloque (S > 16) y celdas de borde incompletas.
        cases = (((1, 1, 3), 32), ((17, 33, 3), 48), ((64, 50, 3), 64), ((300, 257, 3), 80),
                 ((720, 1280, 3), 32), ((1000, 333, 3), 160))
        for shape, n in cases:
            with self.subTest(shape=shape, n=n):
                img = rng.integers(0, 256, shape, dtype=np.uint8)
                out, m = self.run_filter("EXTRA_2", img, kernel_size=n)
                np.testing.assert_array_equal(out, pixel_art_reference(img, n))
                s = pixel_art_cell_size(n, shape[1], shape[0])
                self.assertEqual(m.block_dim, (16, 16, 1))
                self.assertEqual(m.grid_dim, (-(-shape[1] // s), -(-shape[0] // s), 1))

    def test_pixel_art_resolution_is_relative_to_image(self):
        img = np.random.default_rng(3).integers(0, 256, (900, 1600, 3), dtype=np.uint8)
        out, m = self.run_filter("EXTRA_2", img, kernel_size=32)       # S = 50 px -> 32 x 18 celdas
        self.assertEqual(m.grid_dim, (32, 18, 1))
        self.assertTrue(set(np.unique(out)).issubset(set(range(0, 256, 17))))
        cell = out[50:100, 100:150].reshape(-1, 3)
        self.assertTrue((cell == cell[0]).all())

    # ------------------------------------------------------- UPS_IDENTITY
    def test_ups_white_image_is_paper(self):
        out, _ = self.run_filter("UPS_IDENTITY", np.full((40, 60, 3), 255, np.uint8), intensity=0.0)
        self.assertTrue((out == PAPER).all(), out[0, 0])

    def test_ups_black_image_is_mostly_ink(self):
        out, _ = self.run_filter("UPS_IDENTITY", np.zeros((90, 90, 3), np.uint8), intensity=0.0, kernel_size=10)
        ink = (out == INK).all(axis=2)
        self.assertGreater(ink.mean(), 0.75)
        colors = {tuple(c) for c in out.reshape(-1, 3)}
        self.assertTrue(colors.issubset({tuple(c) for c in out[~ink]} | {INK}))

    def test_ups_logo_region_and_blend_rule(self):
        """Logo sintético rojo opaco: verifica la región afectada y la regla de mezcla."""
        with tempfile.TemporaryDirectory() as tmp:
            Image.new("RGBA", (20, 10), (255, 0, 0, 255)).save(Path(tmp) / "ups_logo.png")
            ex = make_executor(tmp, ["UPS_IDENTITY"])
            white = np.full((200, 300, 3), 255, np.uint8)
            base, _ = self.run_filter("UPS_IDENTITY", white, executor=ex, intensity=0.0)
            out, _ = self.run_filter("UPS_IDENTITY", white, executor=ex, intensity=0.5)

        box_w, box_h, pad, margin = 90, 45, 5, 6     # 30% de 300, proporción 2:1, 6% de 90, 3% de 200
        px0, py0 = 300 - margin - box_w - 2 * pad, 200 - margin - box_h - 2 * pad
        plate = np.zeros((200, 300), bool)
        plate[py0:200 - margin, px0:300 - margin] = True
        logo = np.zeros_like(plate)
        logo[py0 + pad:py0 + pad + box_h, px0 + pad:px0 + pad + box_w] = True
        paper = np.array([251.36, 230.92, 183.60])
        np.testing.assert_array_equal(out[~plate], base[~plate])      # fuera de la placa no cambia
        expected_logo = np.rint(paper + 0.5 * (np.array([255, 0, 0]) - paper))
        self.assertLessEqual(np.abs(out[logo].astype(int) - expected_logo.astype(int)).max(), 1)
        np.testing.assert_array_equal(out[plate & ~logo], base[plate & ~logo])  # margen: papel sobre papel

    def test_metrics_are_real_and_consistent(self):
        _, m = self.run_filter("UPS_IDENTITY", np.zeros((100, 250, 3), np.uint8))
        self.assertEqual((m.width, m.height), (250, 100))
        self.assertEqual(m.block_dim, (16, 16, 1))
        self.assertEqual(m.grid_dim, (16, 7, 1))
        self.assertEqual(m.total_threads, 16 * 7 * 256)
        self.assertGreater(m.kernel_time_ms, 0)
        self.assertGreater(m.transfer_time_ms, 0)
        self.assertTrue(m.device_name)

    # -------------------------------------------------------------- MEDIA
    def test_mean_uniform_and_matches_reference(self):
        uniform = np.full((24, 32, 3), [40, 120, 210], dtype=np.uint8)
        out_u, _ = self.run_filter("MEDIA", uniform, kernel_size=5)
        np.testing.assert_array_equal(out_u, uniform)

        rng = np.random.default_rng(11)
        for shape, k in (((1, 1, 3), 3), ((19, 27, 3), 5), ((64, 80, 3), 9)):
            with self.subTest(shape=shape, k=k):
                img = rng.integers(0, 256, shape, dtype=np.uint8)
                out, _ = self.run_filter("MEDIA", img, kernel_size=k)
                ref = mean_reference(img, k // 2)
                self.assertLessEqual(np.abs(out.astype(int) - ref.astype(int)).max(), 1)

    # ------------------------------------------------------------ NITIDEZ
    def test_sharpen_uniform_and_matches_reference(self):
        uniform = np.full((20, 20, 3), [80, 140, 200], dtype=np.uint8)
        out_u, _ = self.run_filter("NITIDEZ", uniform, intensity=1.5)
        np.testing.assert_array_equal(out_u, uniform)

        rng = np.random.default_rng(12)
        img = rng.integers(0, 256, (45, 63, 3), dtype=np.uint8)
        for intensity in (0.5, 1.0, 2.5):
            with self.subTest(intensity=intensity):
                out, _ = self.run_filter("NITIDEZ", img, intensity=intensity)
                ref = sharpen_reference(img, intensity)
                self.assertLessEqual(np.abs(out.astype(int) - ref.astype(int)).max(), 1)

    # --------------------------------------------------------- LAPLACIANO
    def test_laplacian_uniform_is_zero_and_matches_reference(self):
        uniform = np.full((20, 20, 3), 123, dtype=np.uint8)
        out_u, _ = self.run_filter("LAPLACIANO", uniform)
        self.assertTrue((out_u == 0).all())

        rng = np.random.default_rng(13)
        img = rng.integers(0, 256, (37, 51, 3), dtype=np.uint8)
        out, _ = self.run_filter("LAPLACIANO", img)
        ref = laplacian_reference(img)
        np.testing.assert_array_equal(out, ref)

    # ------------------------------------------------------------ EXTRA_1
    def test_cyber_neon_matches_reference(self):
        rng = np.random.default_rng(14)
        img = rng.integers(0, 256, (41, 55, 3), dtype=np.uint8)
        for shift_px, intensity in ((4, 0.6), (10, 1.0), (20, 2.2)):
            with self.subTest(shift_px=shift_px, intensity=intensity):
                out, _ = self.run_filter(
                    "EXTRA_1", img, kernel_size=shift_px, intensity=intensity
                )
                ref = cyber_neon_reference(img, shift_px, intensity)
                self.assertLessEqual(np.abs(out.astype(int) - ref.astype(int)).max(), 1)


@unittest.skipUnless(GPU_OK, "Requiere GPU NVIDIA + PyCUDA")
class GpuIsolationTest(unittest.IsolatedAsyncioTestCase):
    async def test_concurrent_requests_receive_their_own_result(self):
        executor = make_executor(codes=["EXTRA_2"])
        codec = ImageIOAdapter(4096, 4096)
        store = TempResultStore(60)
        usecase = ImageProcessorUseCase(ConcurrencyManager(4, 32, 30), executor, codec, store, 10 * 1024 * 1024)
        rng = np.random.default_rng(7)
        jobs = {str(uuid.uuid4()): rng.integers(0, 256, (int(rng.integers(40, 400)), int(rng.integers(40, 400)), 3),
                                                dtype=np.uint8) for _ in range(12)}
        try:
            outcomes = await asyncio.gather(*(
                usecase.process(rid, str(uuid.uuid4()), codec.encode_png(img), FilterParameters("EXTRA_2"))
                for rid, img in jobs.items()
            ))
            for outcome in outcomes:
                result = codec.decode(store.get(outcome.request_id)[0]).pixels
                np.testing.assert_array_equal(result, pixel_art_reference(jobs[outcome.request_id], 80))
        finally:
            usecase.shutdown()


if __name__ == "__main__":
    unittest.main()
