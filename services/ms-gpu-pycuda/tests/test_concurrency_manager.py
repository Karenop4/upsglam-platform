"""
Capa: Testing (Unit) - ConcurrencyManager: cola FIFO acotada, 429, timeout y
  que ningún permiso se pierda (sin GPU).
"""
import asyncio
import unittest

from app.application.concurrency_manager import ConcurrencyManager
from app.domain.exceptions import QueueCapacityExceededError, QueueTimeoutError


class ConcurrencyManagerTest(unittest.IsolatedAsyncioTestCase):
    async def test_limits_parallelism_and_keeps_fifo_order(self):
        cm = ConcurrencyManager(max_concurrent_tasks=2, max_queue_size=10, queue_timeout_seconds=5)
        running, peak, order = 0, 0, []

        async def job(i):
            nonlocal running, peak
            async with cm.slot():
                running += 1
                peak = max(peak, running)
                order.append(i)
                await asyncio.sleep(0.01)
                running -= 1

        await asyncio.gather(*(job(i) for i in range(8)))
        self.assertEqual(peak, 2)
        self.assertEqual(order, list(range(8)))
        self.assertEqual((cm.active, cm.queued, cm.completed_total), (0, 0, 8))

    async def test_rejects_when_queue_is_full(self):
        cm = ConcurrencyManager(1, 1, 5)
        gate = asyncio.Event()

        async def hold():
            async with cm.slot():
                await gate.wait()

        holder = asyncio.create_task(hold())
        await asyncio.sleep(0)
        waiter = asyncio.create_task(hold())
        await asyncio.sleep(0)
        with self.assertRaises(QueueCapacityExceededError):
            await cm.acquire()
        self.assertEqual(cm.rejected_total, 1)
        gate.set()
        await asyncio.gather(holder, waiter)
        self.assertEqual((cm.active, cm.queued), (0, 0))

    async def test_queue_timeout_does_not_leak_permits(self):
        cm = ConcurrencyManager(1, 5, queue_timeout_seconds=0.05)
        gate = asyncio.Event()

        async def hold():
            async with cm.slot():
                await gate.wait()

        holder = asyncio.create_task(hold())
        await asyncio.sleep(0)
        with self.assertRaises(QueueTimeoutError):
            await cm.acquire()
        gate.set()
        await holder
        self.assertEqual((cm.active, cm.queued, cm.timed_out_total), (0, 0, 1))
        wait_ms = await cm.acquire()  # vuelve a atender después del fallo
        self.assertEqual(wait_ms, 0.0)
        cm.release()

    async def test_cancelled_waiter_returns_permit(self):
        cm = ConcurrencyManager(1, 5, 5)
        await cm.acquire()
        waiter = asyncio.create_task(cm.acquire())
        await asyncio.sleep(0)
        cm.release()          # el permiso se entrega al waiter...
        waiter.cancel()       # ...que se cancela antes de usarlo
        with self.assertRaises(asyncio.CancelledError):
            await waiter
        self.assertEqual((cm.active, cm.queued), (0, 0))

    async def test_measures_queue_wait(self):
        cm = ConcurrencyManager(1, 5, 5)
        await cm.acquire()
        later = asyncio.create_task(cm.acquire())
        await asyncio.sleep(0.03)
        cm.release()
        self.assertGreaterEqual(await later, 25.0)
        cm.release()


if __name__ == "__main__":
    unittest.main()
