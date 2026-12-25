"""Recording hints do not require a GPU, audio fixture or model download."""

import threading
import unittest
from array import array
from unittest.mock import patch

from runtime.qwen_asr_server import RecordingPrefetch, _Recording


class PrefetchTests(unittest.TestCase):
    def setUp(self):
        self.buffer = array("B", [42]) * 65536
        self.prefetch = RecordingPrefetch([memoryview(self.buffer)])
        self.addCleanup(self.prefetch.stop)

    def test_zero_copy_and_cancellation(self):
        view = self.prefetch.views[0]
        self.assertIs(view.obj, self.buffer)
        self.assertTrue(view.readonly)
        recording = _Recording()
        self.prefetch._touch(recording)
        self.assertEqual(recording.first_pass[0], len(self.buffer))
        cancelled = _Recording()
        cancelled.cancelled.set()
        self.prefetch._touch(cancelled)
        self.assertEqual(cancelled.first_pass, (0, None))
        self.assertEqual(self.buffer.count(42), len(self.buffer))

    def test_recording_lifecycle(self):
        self.prefetch.begin()
        self.assertIsNone(self.prefetch.thread, "a warm worker should stay idle")
        self.assertEqual(self.prefetch.take_timing(), {"prefetch": "recent"})
        self.prefetch.last_use -= 20
        touched = threading.Event()
        with patch.object(self.prefetch, "_touch", side_effect=lambda *args, **kw: touched.set() or True) as touch:
            self.prefetch.begin()
            self.assertTrue(touched.wait(1))
            thread = self.prefetch.thread
            self.prefetch.begin()
            self.assertIs(thread, self.prefetch.thread)
            self.prefetch.stop()
            thread.join(timeout=1)
            self.assertFalse(thread.is_alive())
            touch.assert_called_once()
            self.assertEqual(self.prefetch.take_timing()["prefetch_percent"], 0)
            self.assertEqual(self.prefetch.take_timing(), {"prefetch": "skipped"})

    def test_skip_incompatible_view(self):
        prefetch = RecordingPrefetch([object(), memoryview(self.buffer)[::2]])
        prefetch.last_use -= 20
        prefetch.begin()
        self.assertIsNone(prefetch.thread)
        self.assertEqual(prefetch.take_timing(), {"prefetch": "skipped"})

    def test_slow_scan_resumes_after_yields(self):
        # Model 100 distinct pages taking 50 ms apiece. The old 1.5 s
        # cutoff abandoned the scan at page 30 of a 6.3 s recording.
        page = self.prefetch.page
        data = bytearray(100 * page)
        data[::page] = bytes(range(100))
        prefetch = RecordingPrefetch([memoryview(data)[:40 * page], memoryview(data)[40 * page:]])
        prefetch.BLOCK = page
        recording = prefetch.recording = _Recording(started=0)
        clock = 0.0
        seen = []

        def read(block):
            nonlocal clock
            seen.append(block[0])
            clock += 0.05

        def wait(delay):
            nonlocal clock
            clock = min(6.3, clock + delay)
            if clock >= 6.3:
                prefetch.stop()
            return recording.cancelled.is_set()

        with patch("runtime.qwen_asr_server.time.monotonic", side_effect=lambda: clock), \
                patch("runtime.qwen_asr_server.sum", side_effect=read, create=True), \
                patch.object(recording.cancelled, "wait", side_effect=wait) as pauses:
            prefetch._run(recording)
            timing = prefetch.take_timing()
        self.assertEqual(seen, list(range(100)))
        self.assertGreater(pauses.call_count, 1)
        self.assertEqual(timing["prefetch"], "completed")
        self.assertEqual(timing["prefetch_percent"], 100)
        self.assertTrue(5 <= timing["prefetch_seconds"] < 5.11)

    def test_stop_during_block_and_start_another_recording(self):
        # Do not wait for the faulting block, count only completed bytes,
        # and never let its late completion change the next result.
        prefetch = RecordingPrefetch([self.buffer, self.buffer * 3])
        old = prefetch.recording = _Recording(started=0)
        new = _Recording(started=4)
        stalled = threading.Event()
        release = threading.Event()

        def read(block):
            if len(block) > len(self.buffer) // prefetch.page:
                stalled.set()
                release.wait(timeout=2)

        with patch("runtime.qwen_asr_server.sum", side_effect=read, create=True), \
                patch("runtime.qwen_asr_server.time.monotonic", return_value=3.2):
            thread = threading.Thread(target=prefetch._run, args=(old,))
            thread.start()
            try:
                self.assertTrue(stalled.wait(timeout=1))
                prefetch.stop()
                self.assertTrue(thread.is_alive())
                self.assertEqual(prefetch.take_timing(), {
                    "prefetch": "partial", "prefetch_percent": 25, "prefetch_seconds": 3.2,
                })
                prefetch.recording = new
            finally:
                release.set()
                thread.join(timeout=1)
        self.assertFalse(thread.is_alive())
        self.assertEqual(new.first_pass, (0, None))

    def test_refresh_keeps_first_pass_and_is_bounded(self):
        recording = self.prefetch.recording = _Recording(started=0)
        clock = 0.0

        def wait(delay):
            nonlocal clock
            clock += delay
            self.assertLess(clock, 31)
            return False

        with patch("runtime.qwen_asr_server.time.monotonic", side_effect=lambda: clock), \
                patch.object(recording.cancelled, "wait", side_effect=wait) as pauses:
            self.prefetch._run(recording)
            timing = self.prefetch.take_timing()
        self.assertGreater(pauses.call_count, 0)
        self.assertEqual(timing, {"prefetch": "completed", "prefetch_percent": 100, "prefetch_seconds": 0.0})
