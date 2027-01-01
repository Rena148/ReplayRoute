"""Regression tests using FFprobe's six decimal places, without launching OBS."""
import unittest

from compare import count_final_gaps, counter_changes, event_trace, regular_interval
from contention import check_load


class TimingTest(unittest.TestCase):
    def test_expected_encoder_load(self):
        def samples(*counts):
            return [dict(nvenc_sessions=count) for count in counts]
        check_load(samples(0, 1, 1), 0)
        check_load(samples(1, 2, 3, 2, 1), 2)
        for counts, extra in [([], 0), ([None], 0), ([1, 2], 0), ([1, 2], 2)]:
            with self.assertRaises(ValueError):
                check_load(samples(*counts), extra)

    def test_warmup_and_request_boundaries(self):
        trace = [
            "T start 3.0 9 0 0 400".split(),
            "T active 3.1 9 0 0 412".split(),
            "T request 16.1 9 41 1550 1972".split(),
            "T saved 16.3 9 41 1574 1996".split(),
            "T stop 24.2 10 42 2522 2944".split(),
        ]
        result = event_trace(trace, [[9.1]], [(2, {}), (5, dict(nvenc_sessions=2)), (25, {})])
        self.assertEqual(result["markers"][0]["t"], -6.1)
        self.assertEqual(result["from_start_to_request"],
                         dict(lagged=0, skipped=41, total=1550, rendered=1572))
        self.assertEqual(result["from_start_to_stop"],
                         dict(lagged=1, skipped=42, total=2522, rendered=2544))
        self.assertEqual(result["gpu_trace"], [dict(t=-4.1, nvenc_sessions=2)])
        with self.assertRaises(ValueError):
            event_trace(trace[1:], [[9.1]], [])

    def test_counter_timeline(self):
        rows = [[0]*5 + [lag, skip] for lag, skip in [(2, 3), (2, 3), (2, 6), (3, 7)]]
        self.assertEqual(counter_changes(rows), [dict(second=1, lagged=0, skipped=3),
                                                 dict(second=2, lagged=1, skipped=1)])
        with self.assertRaises(ValueError):
            counter_changes(rows[::-1])

    def test_rounded_pts_through_two_minutes(self):
        pts = [float(f"{i / 120:.6f}") for i in range(14401)]
        intervals = [(b - a) * 1000 for a, b in zip(pts, pts[1:])]
        self.assertEqual({round(ms, 3) for ms in intervals}, {8.333, 8.334})
        self.assertTrue(all(regular_interval(ms) for ms in intervals))
        self.assertEqual(count_final_gaps([{"final_interval_ms": round(ms, 3)}
                                           for ms in intervals]), 0)

    def test_irregular_final_intervals(self):
        clips = [{"final_interval_ms": ms} for ms in (0, 8.332, 8.335, 16.666, 16.667, 25)]
        self.assertEqual(count_final_gaps(clips), len(clips))
