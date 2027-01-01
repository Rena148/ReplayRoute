"""Compare two synthetic MP4 replays independently of the Lua timestamp parser.

Run python tests/verify_replay_av.py before.mp4 after.mp4 with 64-bit Python
on Windows and OBS 33 (FFmpeg 8). Override OBS_BIN for a portable installation.
"""
import argparse
from collections import namedtuple
import ctypes as c
import hashlib
import os
from pathlib import Path


# Public struct prefixes from FFmpeg 8 avformat.h, codec_par.h and packet.h.
# FFmpeg allocates every object. Reject other ABI versions before using them.
Ptr, Int, Long = c.c_void_p, c.c_int, c.c_int64
EOF = -541478725  # AVERROR_EOF
NOPTS = -(1 << 63)
Track = namedtuple('Track', 'kind num den id codec tag start duration frames disposition extra')


class Codec(c.Structure):
    _fields_ = [('kind', Int), ('id', Int), ('tag', c.c_uint),
                ('extra', Ptr), ('size', Int)]


class Stream(c.Structure):
    _fields_ = [('cls', Ptr), ('index', Int), ('id', Int), ('codec', c.POINTER(Codec)),
                ('private', Ptr), ('num', Int), ('den', Int), ('start', Long),
                ('duration', Long), ('frames', Long), ('disposition', Int)]


class Format(c.Structure):
    _fields_ = [('cls', Ptr), ('input', Ptr), ('output', Ptr), ('private', Ptr),
                ('io', Ptr), ('flags', Int), ('count', c.c_uint),
                ('streams', c.POINTER(c.POINTER(Stream)))]


class SideData(c.Structure):
    _fields_ = [('data', Ptr), ('size', c.c_size_t), ('kind', Int)]


class Packet(c.Structure):
    _fields_ = [('buf', Ptr), ('pts', Long), ('dts', Long), ('data', Ptr),
                ('size', Int), ('stream', Int), ('flags', Int),
                ('side', c.POINTER(SideData)), ('count', Int), ('duration', Long)]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def libraries():
    require(os.name == 'nt' and c.sizeof(Ptr) == 8, 'Requires 64-bit Windows Python')
    folder = Path(os.getenv('OBS_BIN', r'C:\Program Files\obs-studio\bin\64bit')).resolve()
    with os.add_dll_directory(str(folder)):
        fmt = c.CDLL(str(folder / 'avformat-62.dll'))
        codec = c.CDLL(str(folder / 'avcodec-62.dll'))
    require(fmt.avformat_version() >> 16 == codec.avcodec_version() >> 16 == 62,
            'Requires libavformat and libavcodec 62')
    fmt.av_find_input_format.argtypes = [c.c_char_p]
    fmt.av_find_input_format.restype = Ptr
    fmt.avformat_open_input.argtypes = [c.POINTER(c.POINTER(Format)), c.c_char_p, Ptr, Ptr]
    fmt.av_read_frame.argtypes = [c.POINTER(Format), c.POINTER(Packet)]
    fmt.avformat_close_input.argtypes = [c.POINTER(c.POINTER(Format))]
    fmt.avformat_close_input.restype = None
    codec.av_packet_alloc.restype = c.POINTER(Packet)
    codec.av_packet_unref.argtypes = [c.POINTER(Packet)]
    codec.av_packet_unref.restype = None
    codec.av_packet_free.argtypes = [c.POINTER(c.POINTER(Packet))]
    codec.av_packet_free.restype = None
    return fmt, codec


def demux(path, fmt, codec):
    context = c.POINTER(Format)()
    mov = fmt.av_find_input_format(b'mov')
    require(mov, 'Missing MOV/MP4 demuxer')
    filename = Path(path).resolve(strict=True).as_posix().encode('utf-8')
    rc = fmt.avformat_open_input(c.byref(context), filename, mov, None)
    require(rc >= 0, f'Opening MP4 failed ({rc})')
    packet = codec.av_packet_alloc()
    try:
        require(packet, 'Cannot allocate packet')
        tracks = []
        for i in range(context.contents.count):
            s = context.contents.streams[i].contents
            p = s.codec.contents
            require(s.index == i and s.num > 0 and s.den > 0 and p.kind in (0, 1),
                    f'Invalid or unsupported stream {i}')
            tracks.append(Track(p.kind, s.num, s.den, s.id, p.id, p.tag, s.start, s.duration,
                                s.frames, s.disposition, c.string_at(p.extra, p.size)))
        packets = [[] for _ in tracks]
        while True:
            rc = fmt.av_read_frame(context, packet)
            if rc == EOF:
                break
            require(rc >= 0, f'Demuxing failed ({rc})')
            p = packet.contents
            require(NOPTS not in (p.pts, p.dts) and p.size > 0 and 0 <= p.stream < len(tracks),
                    'Missing packet payload or timestamps')
            digest = hashlib.sha256(c.string_at(p.data, p.size)).digest()
            side = tuple((d.kind, c.string_at(d.data, d.size))
                         for d in (p.side[:p.count] if p.count else ()))
            packets[p.stream].append((p.pts, p.dts, p.duration, p.flags, digest, side))
            codec.av_packet_unref(packet)
        return tracks, packets
    finally:
        codec.av_packet_free(c.byref(packet))
        fmt.avformat_close_input(c.byref(context))


def verify(before, after):
    libs = libraries()
    tracks, original = demux(before, *libs)
    updated, fixed = demux(after, *libs)
    require(tracks == updated, 'Stream parameters, declared boundaries or track list changed')
    video = [i for i, track in enumerate(tracks) if track.kind == 0]
    require(len(video) == 1 and len(tracks) >= 2, 'Expected one video and at least one audio track')
    v = video[0]
    for i, (source, result) in enumerate(zip(original, fixed)):
        require(source and len(source) == len(result) == tracks[i].frames,
                f'Track {i} incomplete or packet count changed')
        for j, (old, new) in enumerate(zip(source, result)):
            require(old == new or (i == v and old[1:] == new[1:]),
                    f'Track {i} packet {j} changed payload, timing or side data')
    stream = tracks[v]
    period, remainder = divmod(stream.den, 120 * stream.num)
    require(not remainder and len(original[v]) >= 3, 'Expected a 120 FPS time base')
    pts = [p[0] for p in original[v]]
    new_pts = [p[0] for p in fixed[v]]
    last = pts.index(max(pts))  # presentation order can differ from decode order
    require(not (original[v][last][3] & 1), 'Last presented picture is a keyframe')
    require([i for i in range(len(pts)) if pts[i] != new_pts[i]] == [last],
            'Expected exactly one changed PTS on the last presented frame')
    shift = pts[last] - new_pts[last]
    require(shift in (period, 2 * period) and new_pts[last] == max(new_pts),
            'Unexpected final PTS correction or presentation order changed')
    ordered = sorted(new_pts)
    require(all(b - a == period for a, b in zip(ordered, ordered[1:])),
            'Repaired presentation times are not uniformly spaced at 120 FPS')
    require(ordered[0] == stream.start and
            ordered[-1] + fixed[v][last][2] == stream.start + stream.duration,
            'Corrected video does not span its declared presentation interval')
    print(f'PASS {len(pts)} video packets, {len(tracks) - 1} audio tracks, '
          f'{sum(map(len, original)) - len(pts)} audio packets. '
          f'Only final video PTS changed by {-1000 * shift * stream.num / stream.den:.3f} ms.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('before', type=Path)
    parser.add_argument('after', type=Path)
    args = parser.parse_args()
    verify(args.before, args.after)
