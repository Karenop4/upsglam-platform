"""
Capa: Testing (GPU Integration) - Ejecuta los kernels reales con PyCUDA.
  Se omite automáticamente si no hay GPU NVIDIA / PyCUDA (no hay fallback CPU).
  La referencia NumPy existe SOLO para validar el resultado en pruebas; el
  servicio nunca procesa en CPU.
"""
import asyncio
import unittest
import uuid

import numpy as np

from app.application.concurrency_manager import ConcurrencyManager
from app.application.filter_registry import FILTER_REGISTRY, build_kernel_args, resolve_parameters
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

SEPIA = np.array([[0.393, 0.769, 0.189], [0.349, 0.686, 0.168], [0.272, 0.534, 0.131]], dtype=np.float32)
EMBOSS = np.array([[-1, -1, 0], [-1, 0, 1], [0, 1, 1]], dtype=np.float32)


def emboss_sepia_reference(img: np.ndarray, intensity: float) -> np.ndarray:
    padded = np.pad(img.astype(np.float32), ((1, 1), (1, 1), (0, 0)), mode="edge")
    h, w, _ = img.shape
    acc = np.zeros((h, w, 3), dtype=np.float32)
    for i in range(3):
        for j in range(3):
            acc += EMBOSS[i, j] * padded[i:i + h, j:j + w]
    relief = np.clip(128.0 + intensity * acc, 0, 255)
    return np.rint(np.clip(relief @ SEPIA.T, 0, 255)).astype(np.uint8)


@unittest.skipUnless(GPU_OK, "Requiere GPU NVIDIA + PyCUDA")
class GpuKernelTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        settings = Settings.from_env()
        cls.executor = PyCudaKernelExecutor(_CTX, settings.kernels_dir, settings.assets_dir)
        cls.executor.warm_up(FILTER_REGISTRY.values())

    def run_filter(self, code, pixels, **params):
        spec, resolved = resolve_parameters(FilterParameters(code, **params))
        return self.executor.execute(spec, pixels, build_kernel_args(spec, resolved))

    def test_all_kernels_compile(self):
        status = self.executor.filter_status(FILTER_REGISTRY.values())
        for code in ("MEDIA", "NITIDEZ", "LAPLACIANO", "EXTRA_1", "EXTRA_2"):
            self.assertEqual(status[code], "READY", status)

    def test_emboss_sepia_uniform_image_known_result(self):
        out, _ = self.run_filter("EXTRA_2", np.full((5, 7, 3), 77, np.uint8))
        self.assertTrue((out == (173, 154, 120)).all(), out[0, 0])

    def test_emboss_sepia_matches_reference(self):
        rng = np.random.default_rng(42)
        for shape, intensity in (((1, 1, 3), 1.0), ((17, 33, 3), 1.0), ((64, 50, 3), 2.5), ((300, 257, 3), 0.3)):
            with self.subTest(shape=shape, intensity=intensity):
                img = rng.integers(0, 256, shape, dtype=np.uint8)
                out, _ = self.run_filter("EXTRA_2", img, intensity=intensity)
                diff = np.abs(out.astype(int) - emboss_sepia_reference(img, intensity).astype(int))
                self.assertLessEqual(diff.max(), 1)  # redondeo float32 en GPU vs NumPy

    def test_metrics_are_real_and_consistent(self):
        _, m = self.run_filter("EXTRA_2", np.zeros((100, 250, 3), np.uint8))
        self.assertEqual((m.width, m.height), (250, 100))
        self.assertEqual(m.block_dim, (16, 16, 1))
        self.assertEqual(m.grid_dim, (16, 7, 1))
        self.assertEqual(m.total_threads, 16 * 7 * 256)
        self.assertGreater(m.kernel_time_ms, 0)
        self.assertGreater(m.transfer_time_ms, 0)
        self.assertTrue(m.device_name)


@unittest.skipUnless(GPU_OK, "Requiere GPU NVIDIA + PyCUDA")
class GpuIsolationTest(unittest.IsolatedAsyncioTestCase):
    async def test_concurrent_requests_receive_their_own_result(self):
        settings = Settings.from_env()
        executor = PyCudaKernelExecutor(_CTX, settings.kernels_dir, settings.assets_dir)
        executor.warm_up([FILTER_REGISTRY["EXTRA_2"]])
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
                img = jobs[outcome.request_id]
                result = codec.decode(store.get(outcome.request_id)[0]).pixels
                self.assertEqual(result.shape, img.shape)
                self.assertLessEqual(np.abs(result.astype(int) - emboss_sepia_reference(img, 1.0)).max(), 1)
        finally:
            usecase.shutdown()


if __name__ == "__main__":
    unittest.main()
