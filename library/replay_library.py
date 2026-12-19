"""ReplayRoute Library 3.0.0. Local, user-selected Windows video folders only."""

from __future__ import annotations

import ctypes
import json
import os
import re
import sqlite3
import stat
from contextlib import closing, contextmanager
from ctypes import wintypes
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

VERSION = "3.0.0"
STATE_NAME = "obs_organizer_state.json"
VIDEOS = {".mp4", ".mkv", ".mov", ".flv", ".m4v", ".avi", ".ts", ".m2ts", ".webm"}
RESERVED = re.compile(r"CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[0-9¹²³]", re.I)


class Refused(Exception):
    """A reason key the UI can translate, with an optional path."""

    def __init__(self, key, path=""):
        self.key, self.path = key, str(path)
        super().__init__(key, self.path)


def valid_folder(name: str) -> bool:
    return bool(name and name.strip() == name and len(name.encode("utf-8")) <= 120
                and not name.startswith(".") and not name.endswith(".")
                and not RESERVED.fullmatch(name.partition(".")[0].rstrip())
                and not re.search(r'[\x00-\x1f<>:"/\\|?*]', name))


def _local(path: Path):
    if (os.name != "nt" or not path.is_absolute() or len(path.drive) != 2
            or ctypes.windll.kernel32.GetDriveTypeW(path.anchor) not in (2, 3, 6)):
        raise Refused("local", path)


def _link(info):
    return bool(info.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT)


def _identity(info):
    return (info.st_dev, info.st_ino, getattr(info, "st_birthtime_ns", 0),
            info.st_size, info.st_mtime_ns)


class _RenameInfo(ctypes.Structure):
    _fields_ = [("flags", wintypes.DWORD), ("root", wintypes.HANDLE),
                ("length", wintypes.DWORD), ("name", wintypes.WCHAR * 1)]


@contextmanager
def _lock_clip(path):
    """Deny writers and other renames through the final check and rename."""
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
                                  wintypes.LPVOID, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    kernel.CreateFileW.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    # DELETE | FILE_READ_ATTRIBUTES, FILE_SHARE_READ, OPEN_EXISTING, OPEN_REPARSE_POINT
    handle = kernel.CreateFileW(str(path), 0x10080, 1, None, 3, 0x00200000, None)
    if handle == ctypes.c_void_p(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        yield kernel, handle
    finally:
        kernel.CloseHandle(handle)


def _rename_handle(kernel, handle, target):
    """Native same-volume FileRenameInfo with ReplaceIfExists left false."""
    kernel.SetFileInformationByHandle.argtypes = [
        wintypes.HANDLE, ctypes.c_int, wintypes.LPVOID, wintypes.DWORD]
    raw = str(target).encode("utf-16-le")
    buf = ctypes.create_string_buffer(ctypes.sizeof(_RenameInfo) + len(raw))
    _RenameInfo.from_buffer(buf).length = len(raw)
    ctypes.memmove(ctypes.addressof(buf) + _RenameInfo.name.offset, raw, len(raw))
    if not kernel.SetFileInformationByHandle(handle, 3, buf, ctypes.sizeof(buf)):
        raise ctypes.WinError(ctypes.get_last_error())


def _check_intent(path: Path):
    if os.path.lexists(path.with_name(path.name + ".intent")):
        raise Refused("intent", path)


def _read_state(path: Path):
    """Protect live and reserved paths. Never edit, recover or create OBS state."""
    try:
        _local(path)
        _check_intent(path)
        info = path.lstat()
        if path.name.lower() != STATE_NAME or _link(info):
            raise ValueError
        state = json.loads(path.read_text(encoding="utf-8-sig"))
        if state["version"] != 2 or not isinstance(state["queue"], list):
            raise ValueError
        names = set()
        for row in state["queue"]:
            if not row["src"]:
                raise ValueError
            paths = [row.get(field) for field in ("src", "dst", "undo_from", "original")]
            for line in row.get("undo_stack", "").splitlines():
                if line:
                    seq, group, name = line.split("|", 2)
                    if not seq.isdigit() or not group.isdigit() or not name:
                        raise ValueError
                    paths.append(name)
            for name in paths:
                if name:
                    p = Path(name)
                    if not p.is_absolute():
                        raise ValueError
                    names.add(Path(os.path.normpath(p)))
        return names, _identity(info)
    except (OSError, AttributeError, TypeError, KeyError, ValueError, RecursionError) as exc:
        raise Refused("state", path) from exc


@dataclass(frozen=True)
class Clip:
    path: Path
    signature: tuple
    modified: str
    game: str
    status: str

    @property
    def size(self):
        return self.signature[3]


@dataclass(frozen=True)
class Scan:
    clips: list[Clip]
    skipped: int
    state_error: Refused | None


@dataclass(frozen=True)
class Move:
    source: Path
    target: Path
    signature: tuple


@dataclass(frozen=True)
class Plan:
    moves: list[Move]
    skipped: int = 0
    undo_batch: int | None = None


def filtered(clips, query="", game=None, date="", status=None):
    query = query.strip().casefold()
    return [clip for clip in clips if (not query or query in clip.path.name.casefold()
                                       or query in clip.game.casefold())
            and (game is None or clip.game == game)
            and clip.modified.startswith(date.strip())
            and (not status or clip.status == status)]


class Library:
    """Moves stay within a single root. Only commit() changes video paths."""

    def __init__(self, root: Path, state: Path | None, history: Path | None = None):
        _local(root)
        if _link(root.lstat()):
            raise Refused("local", root)
        self.root = root.resolve(strict=True)
        _local(self.root)
        info = self.root.stat()
        if not stat.S_ISDIR(info.st_mode) or _link(info):
            raise Refused("local", root)
        self.volume = info.st_dev
        self.state = state
        self.history = history or Path(os.environ["LOCALAPPDATA"]) / "ReplayRoute" / "library.sqlite3"

    def _protection(self):
        if self.state is None:
            raise Refused("connect")
        return _read_state(self.state)

    def scan(self) -> Scan:
        try:
            protected, _ = self._protection()
            error = None
        except Refused as exc:
            protected, error = set(), exc
        clips, pending, skipped = [], [self.root], 0
        while pending:
            folder = pending.pop()
            try:
                with os.scandir(folder) as entries:
                    for entry in entries:
                        path = Path(entry.path)
                        try:
                            info = path.lstat()
                            if _link(info) or info.st_dev != self.volume:
                                skipped += 1
                                continue
                            if stat.S_ISDIR(info.st_mode):
                                pending.append(path)
                            elif stat.S_ISREG(info.st_mode) and path.suffix.lower() in VIDEOS:
                                group = path.relative_to(self.root).parts
                                game = group[0] if len(group) > 1 else ""
                                if game.casefold() in ("unclassified", "sin clasificar"):
                                    game = ""
                                status = "organized" if game else "unclassified"
                                if path in protected or info.st_nlink != 1 or not info.st_ino:
                                    status = "protected"
                                when = datetime.fromtimestamp(info.st_mtime).strftime("%Y-%m-%d %H:%M")
                                clips.append(Clip(path, _identity(info), when, game, status))
                        except (OSError, OverflowError, ValueError):
                            skipped += 1
            except OSError:
                if folder == self.root:
                    raise
                skipped += 1
        clips.sort(key=lambda c: c.signature[-1], reverse=True)
        return Scan(clips, skipped, error)

    def _check_path(self, path):
        if (not path.is_relative_to(self.root) or path.suffix.lower() not in VIDEOS
                or ".." in path.parts or any(":" in p for p in path.parts[1:])):
            raise Refused("local", path)
        for directory in reversed(path.parents):
            if directory.is_relative_to(self.root):
                try:
                    info = directory.lstat()
                except FileNotFoundError:
                    if directory == self.root:
                        raise
                    break
                if _link(info) or info.st_dev != self.volume or not stat.S_ISDIR(info.st_mode):
                    raise Refused("local", directory)

    def check_clip(self, path, expected):
        self._check_path(path)
        info = path.lstat()
        if (_link(info) or info.st_nlink != 1 or not stat.S_ISREG(info.st_mode)
                or not info.st_ino or _identity(info) != expected or info.st_dev != self.volume):
            raise Refused("changed", path)

    def plan(self, selection, game, by_month=False) -> Plan:
        if not valid_folder(game):
            raise Refused("folder")
        reserved, _ = self._protection()
        moves, skipped = [], 0
        for clip in selection:
            folder = self.root / game
            if by_month:
                folder /= clip.modified[:7]
            if clip.path.parent == folder or clip.path in reserved or clip.status == "protected":
                skipped += 1
                continue
            self.check_clip(clip.path, clip.signature)
            dest = folder / clip.path.name
            self._check_path(dest)
            for n in range(1, 10001):
                if dest not in reserved and not os.path.lexists(dest):
                    break
                dest = folder / f"{clip.path.stem} ({n}){clip.path.suffix}"
            else:
                raise Refused("occupied", dest)
            reserved.add(dest)
            moves.append(Move(clip.path, dest, clip.signature))
        return Plan(moves, skipped)

    @property
    def _key(self):
        return os.path.normcase(self.root)

    def _record(self, db, moves):
        db.execute("""CREATE TABLE IF NOT EXISTS moves
                      (root TEXT, batch INTEGER, src TEXT, dst TEXT, sig TEXT,
                       PRIMARY KEY (root,batch,src))""")
        batch = db.execute("SELECT IFNULL(MAX(batch),0)+1 FROM moves WHERE root=?",
                           (self._key,)).fetchone()[0]
        db.executemany("INSERT INTO moves VALUES(?,?,?,?,?)",
                       [(self._key, batch, str(m.source.relative_to(self.root)),
                         str(m.target.relative_to(self.root)), json.dumps(m.signature)) for m in moves])
        db.commit()  # Commit intent before any rename, including interrupted batches.
        return batch

    def undo_plan(self) -> Plan:
        if not self.history.is_file():
            return Plan([])
        protected, _ = self._protection()
        with closing(sqlite3.connect(self.history)) as db:
            batches = db.execute("SELECT DISTINCT batch FROM moves WHERE root=? ORDER BY batch DESC",
                                 (self._key,))
            for batch, in batches:
                moves = []
                for src, dst, sig in db.execute("SELECT src,dst,sig FROM moves WHERE root=? AND batch=?",
                                                (self._key, batch)):
                    original, current = self.root / src, self.root / dst
                    expected = tuple(json.loads(sig))
                    self._check_path(original)
                    self._check_path(current)
                    if os.path.lexists(original) and _identity(original.lstat()) == expected:
                        # The forward rename never ran or this undo already succeeded.
                        continue
                    move = Move(current, original, expected)
                    self._validate(move, protected)
                    moves.append(move)
                if moves:
                    return Plan(moves, undo_batch=batch)
        return Plan([])

    def _validate(self, move, protected):
        if move.source in protected or move.target in protected:
            raise Refused("tracked", move.source)
        self.check_clip(move.source, move.signature)
        self._check_path(move.target)
        if os.path.lexists(move.target):
            raise Refused("occupied", move.target)

    def commit(self, plan: Plan):
        """Apply exactly the previewed paths. Stop on change, never replace or copy."""
        if not plan.moves:
            return
        protected, state_id = self._protection()
        for move in plan.moves:
            self._validate(move, protected)
        self.history.parent.mkdir(parents=True, exist_ok=True)
        with closing(sqlite3.connect(self.history)) as db:
            batch = plan.undo_batch or self._record(db, plan.moves)
            completed = 0
            try:
                for move in plan.moves:
                    self._validate(move, protected)
                    move.target.parent.mkdir(parents=True, exist_ok=True)
                    with _lock_clip(move.source) as (kernel, handle):
                        self._validate(move, protected)
                        _check_intent(self.state)
                        if _identity(self.state.lstat()) != state_id:
                            raise Refused("state_changed", self.state)
                        _rename_handle(kernel, handle, move.target)
                        completed += 1
            finally:
                # A lock or a late collision must not leave an unperformed step
                # hiding older undo batches when that file later changes.
                if plan.undo_batch:
                    forget = [m.target for m in plan.moves[:completed]]
                else:
                    forget = [m.source for m in plan.moves[completed:]]
                    if completed:
                        db.execute("DELETE FROM moves WHERE root=? AND batch<=?", (self._key, batch - 20))
                db.executemany("DELETE FROM moves WHERE root=? AND batch=? AND src=?",
                               [(self._key, batch, str(p.relative_to(self.root))) for p in forget])
                db.commit()
