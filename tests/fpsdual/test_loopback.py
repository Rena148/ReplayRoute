"""Unit tests for the RTMP reader. No OBS process or sockets required."""
import unittest

from loopback import FlvCounter


def tag(stamp, kind=9):
    # Opaque packet payload. Only the FLV timestamp and AVC/AAC tag headers
    # are needed to model the data delivered by the loopback receiver.
    data = b"\x27\x01\x00\x00\x00\xff" if kind == 9 else b"\xaf\x01\xff"
    head = bytes([kind]) + len(data).to_bytes(3, "big")
    head += (stamp & 0xffffff).to_bytes(3, "big") + bytes([stamp >> 24]) + bytes(3)
    return head + data + (len(head) + len(data)).to_bytes(4, "big")


def sample(skip=None):
    result = FlvCounter()
    stream = b"FLV\x01\x05" + bytes([0, 0, 0, 9]) + bytes(4) + tag(0, 8)
    # Cross the FLV extended timestamp boundary and split headers over reads.
    stream += b"".join(tag(2**24 - 1100 + round(i * 1000 / 60)) for i in range(630) if i != skip)
    for pos in range(0, len(stream), 13):
        result.feed(stream[pos:pos + 13])
    return result


class LoopbackTest(unittest.TestCase):
    def test_complete(self):
        metrics = sample().metrics()
        self.assertTrue(metrics["cadence_ok"])
        self.assertEqual((metrics["frames"], metrics["fps"], metrics["audio_packets"]), (630, 60.002, 1))

    def test_missing_frame_despite_rounded_fps(self):
        metrics = sample(skip=135).metrics()
        self.assertEqual(round(metrics["fps"]), 60)
        self.assertFalse(metrics["cadence_ok"])
        self.assertEqual(metrics["interval_anomalies"], 1)

    def test_incomplete_and_invalid(self):
        result = sample()
        result.feed(tag(0)[:-1])
        self.assertFalse(result.metrics()["cadence_ok"])
        with self.assertRaises(ValueError):
            FlvCounter().feed(bytes(13))
        with self.assertRaises(ValueError):
            FlvCounter().metrics()


if __name__ == "__main__":
    unittest.main()
