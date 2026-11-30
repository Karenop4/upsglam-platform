"""
Capa: Testing (Contract) - Endpoints HTTP con un ejecutor GPU falso: verifica
  códigos de estado, formato de errores y aislamiento entre solicitudes sin
  necesitar GPU. El comportamiento real de los kernels se prueba en
  test_gpu_kernels.py.
"""
import io
import unittest
import uuid
from types import SimpleNamespace

import numpy as np
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

from app.application.concurrency_manager import ConcurrencyManager
from app.application.image_processor_usecase import ImageProcessorUseCase
from app.domain.entities import GpuMetrics
from app.domain.exceptions import GpuProcessingError, GpuUnavailableError
from app.infrastructure.api.routes import register_error_handlers, router
from app.infrastructure.imaging.image_io import ImageIOAdapter
from app.infrastructure.storage.temp_result_store import TempResultStore


class FakeContext:
    def __init__(self, available=True):
        self.available = available
        self.error = None if available else "sin GPU"
        self.device_name = "FakeGPU"

    def ensure_available(self):
        if not self.available:
            raise GpuUnavailableError(self.error)

    def diagnostics(self):
        return {"status": "UP" if self.available else "DOWN"}


class FakeExecutor:
    """Invierte la imagen (solo para pruebas de contrato) y reporta métricas fijas."""

    corrupted = ""

    def __init__(self, fail=False):
        self.fail = fail

    def filter_status(self, specs):
        return {s.code: "READY" for s in specs}

    def execute(self, spec, pixels, kernel_args):
        if self.fail:
            raise GpuProcessingError("fallo simulado", launched=True)
        h, w, _ = pixels.shape
        metrics = GpuMetrics(w, h, (16, 16, 1), ((w + 15) // 16, (h + 15) // 16, 1),
                             ((w + 15) // 16) * ((h + 15) // 16) * 256, 0.5, 0.1, None, "FakeGPU")
        return 255 - pixels, metrics


def make_client(executor=None, context=None, max_file_bytes=1024 * 1024):
    concurrency = ConcurrencyManager(2, 4, 5)
    store = TempResultStore(60)
    executor = executor or FakeExecutor()
    usecase = ImageProcessorUseCase(concurrency, executor, ImageIOAdapter(256, 256), store, max_file_bytes)
    app = FastAPI()
    register_error_handlers(app)
    app.include_router(router, prefix="/internal/gpu")
    app.state.container = SimpleNamespace(
        settings=SimpleNamespace(max_file_bytes=max_file_bytes),
        context=context or FakeContext(), executor=executor,
        concurrency=concurrency, store=store, usecase=usecase,
    )
    return TestClient(app, raise_server_exceptions=False)


def png(color=(10, 20, 30), size=(20, 12)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", size, color).save(buf, format="PNG")
    return buf.getvalue()


def headers(rid=None):
    return {"X-Request-Id": rid or str(uuid.uuid4()), "X-User-Id": str(uuid.uuid4())}


class RoutesTest(unittest.TestCase):
    def setUp(self):
        self.client = make_client()

    def post(self, data=None, files=None, hdrs=None):
        return self.client.post(
            "/internal/gpu/process",
            data=data or {"filterCode": "EXTRA_2"},
            files=files or {"image": ("a.png", png(), "image/png")},
            headers=hdrs or headers(),
        )

    def test_process_and_download_result(self):
        rid = str(uuid.uuid4())
        res = self.post(data={"filterCode": "MEDIA", "kernelSize": "7"}, hdrs=headers(rid))
        self.assertEqual(res.status_code, 200, res.text)
        body = res.json()
        self.assertEqual(body["requestId"], rid)
        self.assertEqual(body["parameters"], {"kernelSize": 7})
        self.assertEqual(body["gpuMetrics"]["gridDim"], {"x": 2, "y": 1, "z": 1})
        self.assertEqual(body["gpuMetrics"]["totalThreads"], 512)
        self.assertIsNotNone(body["gpuMetrics"]["queueWaitMs"])

        img = self.client.get(body["result"]["downloadPath"])
        self.assertEqual(img.status_code, 200)
        out = np.asarray(Image.open(io.BytesIO(img.content)))
        self.assertTrue((out == (245, 235, 225)).all())
        self.assertEqual(self.client.delete(body["result"]["downloadPath"]).status_code, 204)
        self.assertEqual(self.client.get(body["result"]["downloadPath"]).json()["errorCode"], "RESULT_NOT_FOUND")

    def test_each_request_gets_its_own_result(self):
        ids = {}
        for color in ((0, 0, 0), (100, 100, 100), (200, 50, 0)):
            rid = str(uuid.uuid4())
            files = {"image": ("x.png", png(color), "image/png")}
            self.assertEqual(self.post(files=files, hdrs=headers(rid)).status_code, 200)
            ids[rid] = color
        for rid, color in ids.items():
            out = np.asarray(Image.open(io.BytesIO(self.client.get(f"/internal/gpu/results/{rid}").content)))
            self.assertEqual(tuple(out[0, 0]), tuple(255 - c for c in color))

    def assertError(self, res, status, code):
        self.assertEqual(res.status_code, status, res.text)
        body = res.json()
        self.assertEqual(body["errorCode"], code)
        self.assertEqual(body["status"], "FAILED")
        self.assertFalse(body["metricsAvailable"])
        self.assertIsNone(body["gpuMetrics"])

    def test_invalid_inputs(self):
        self.assertError(self.post(files={"image": ("a.png", b"not an image at all", "image/png")}), 400, "INVALID_IMAGE")
        self.assertError(self.post(data={"filterCode": "NOPE"}), 400, "UNKNOWN_FILTER")
        self.assertError(self.post(data={"filterCode": "MEDIA", "kernelSize": "4"}), 400, "INVALID_PARAMETERS")
        self.assertError(self.post(data={"filterCode": "MEDIA", "kernelSize": "abc"}), 400, "INVALID_PARAMETERS")
        self.assertError(self.post(data={"filterCode": "NITIDEZ", "intensity": "nan"}), 400, "INVALID_PARAMETERS")
        self.assertError(self.post(data={"filterCode": "LAPLACIANO", "intensity": "1"}), 400, "INVALID_PARAMETERS")
        self.assertError(self.post(files={"image": ("a.png", png(size=(300, 10)), "image/png")}),
                         400, "IMAGE_TOO_LARGE_DIMENSIONS")
        self.assertError(self.post(hdrs={"X-Request-Id": "../etc", "X-User-Id": str(uuid.uuid4())}),
                         400, "INVALID_PARAMETERS")
        missing = self.client.post("/internal/gpu/process", data={"filterCode": "MEDIA"}, headers=headers())
        self.assertError(missing, 400, "INVALID_PARAMETERS")
        # El servicio sigue atendiendo después de las entradas inválidas.
        self.assertEqual(self.post().status_code, 200)

    def test_file_too_large(self):
        client = make_client(max_file_bytes=100)
        res = client.post("/internal/gpu/process", data={"filterCode": "EXTRA_2"},
                          files={"image": ("a.png", png(size=(64, 64)) + b"0" * 200, "image/png")},
                          headers=headers())
        self.assertError(res, 413, "IMAGE_TOO_LARGE_BYTES")

    def test_gpu_unavailable_is_503_not_cpu_fallback(self):
        client = make_client(context=FakeContext(available=False))
        res = client.post("/internal/gpu/process", data={"filterCode": "EXTRA_2"},
                          files={"image": ("a.png", png(), "image/png")}, headers=headers())
        self.assertError(res, 503, "GPU_UNAVAILABLE")
        self.assertEqual(client.get("/internal/gpu/health").status_code, 503)

    def test_gpu_failure_then_recovery(self):
        executor = FakeExecutor(fail=True)
        client = make_client(executor=executor)
        send = lambda: client.post("/internal/gpu/process", data={"filterCode": "EXTRA_2"},
                                   files={"image": ("a.png", png(), "image/png")}, headers=headers())
        res = send()
        self.assertEqual(res.status_code, 500)
        self.assertEqual(res.json()["errorCode"], "GPU_PROCESSING_FAILED")
        executor.fail = False
        self.assertEqual(send().status_code, 200)
        self.assertEqual(client.app.state.container.concurrency.active, 0)

    def test_catalog(self):
        res = self.client.get("/internal/gpu/filters")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(len(res.json()), 6)


if __name__ == "__main__":
    unittest.main()
