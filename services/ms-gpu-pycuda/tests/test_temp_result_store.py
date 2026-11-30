"""
Capa: Testing (Unit) - TempResultStore: TTL, capacidad y aislamiento por clave.
"""
import unittest

from app.domain.exceptions import ResultNotFoundError
from app.infrastructure.storage.temp_result_store import TempResultStore


class FakeClock:
    def __init__(self):
        self.now = 0.0

    def __call__(self):
        return self.now


class TempResultStoreTest(unittest.TestCase):
    def test_put_get_delete(self):
        store = TempResultStore(ttl_seconds=10)
        store.put("a", b"AAA", "image/png")
        store.put("b", b"BB", "image/png")
        self.assertEqual(store.get("a"), (b"AAA", "image/png"))
        self.assertEqual(store.get("b")[0], b"BB")
        store.delete("a")
        store.delete("a")  # idempotente
        with self.assertRaises(ResultNotFoundError):
            store.get("a")

    def test_expires_after_ttl(self):
        clock = FakeClock()
        store = TempResultStore(ttl_seconds=5, clock=clock)
        store.put("a", b"x", "image/png")
        clock.now = 4.9
        store.get("a")
        clock.now = 5.0
        with self.assertRaises(ResultNotFoundError):
            store.get("a")
        self.assertEqual(store.snapshot()["totalBytes"], 0)

    def test_evicts_oldest_when_full(self):
        store = TempResultStore(ttl_seconds=60, max_total_bytes=10)
        store.put("a", b"12345", "image/png")
        store.put("b", b"12345", "image/png")
        store.put("c", b"123", "image/png")
        with self.assertRaises(ResultNotFoundError):
            store.get("a")
        self.assertEqual(store.snapshot(), {"entries": 2, "totalBytes": 8, "maxTotalBytes": 10, "ttlSeconds": 60})


if __name__ == "__main__":
    unittest.main()
