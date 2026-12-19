"""Run with python -m unittest discover -s library on Windows."""

import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

from replay_library import Library, Refused, STATE_NAME, _rename_handle, filtered, valid_folder


@unittest.skipUnless(os.name == "nt", "Windows rename and local volume semantics required")
class LibraryTest(unittest.TestCase):
    def setUp(self):
        sandbox = tempfile.TemporaryDirectory(prefix="rr-library-")
        self.addCleanup(sandbox.cleanup)
        self.home = Path(sandbox.name).resolve()
        self.root = self.home / "Vídeos"
        self.root.mkdir()
        self.state = self.home / STATE_NAME
        self.write_state([])
        self.history = self.home / "moves.sqlite3"
        self.lib = Library(self.root, self.state, self.history)

    def write_state(self, rows):
        self.state.write_text(json.dumps({"version": 2, "queue": rows}, default=str), encoding="utf-8")

    def video(self, relative, content=b"example"):
        path = self.root / relative
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_bytes(content)
        return path

    def test_filter_video_metadata(self):
        self.video("demo.txt")
        first = self.video("old.WEBM")
        self.video("Halo/2025-07/A.mkv")
        self.video("Unclassified/Halo.mp4")
        self.video("Carrera/B.MOV")
        scan = self.lib.scan()
        self.assertEqual(len(scan.clips), 4)
        self.assertIsNone(scan.state_error)
        self.assertEqual(len(filtered(scan.clips, "haLO")), 2)
        self.assertEqual(len(filtered(scan.clips, status="unclassified")), 2)
        self.assertEqual(len(filtered(scan.clips, game="Halo")), 1)
        clip = filtered(scan.clips, query="old")[0]
        self.assertEqual(filtered(scan.clips, "OLD", date=clip.modified[:7])[0].path, first)
        self.assertFalse(filtered(scan.clips, date="2000"))
        self.assertEqual(clip.size, len(b"example"))

    def test_protect_state_and_undo_paths(self):
        refs = [self.video(f"launch-{i}.mp4") for i in range(6)]
        self.write_state([dict(src=refs[0], dst=refs[1], original=refs[2], undo_from=refs[3],
                               undo_stack=f"3|9|{refs[4]}\n1|2|{refs[5]}\n"),
                          dict(src=self.root / "Rocket" / "extra.mkv", phase="blocked")])
        state = self.state.read_bytes()
        self.video("extra.mkv")
        scan = self.lib.scan()
        self.assertEqual(len(filtered(scan.clips, status="protected")), 6)
        plan = self.lib.plan(scan.clips, "Rocket")
        self.assertEqual(plan.skipped, 6)
        self.assertEqual(plan.moves[0].target.name, "extra (1).mkv")
        self.lib.commit(plan)
        self.assertTrue(all(path.exists() for path in refs))
        self.assertEqual(state, self.state.read_bytes())

    def test_read_only_on_unknown_queue(self):
        self.video("a.mp4")
        unlocked = self.lib.scan().clips
        plan = self.lib.plan(unlocked, "Rocket")
        for data in ("{", '{"version":4,"queue":[]}', '{"version":2,"queue":[{}]}', "[]"):
            self.state.write_text(data, encoding="utf-8")
            scan = self.lib.scan()
            self.assertEqual(len(scan.clips), 1)
            self.assertIsNotNone(scan.state_error)
            with self.assertRaises(Refused):
                self.lib.commit(plan)
        self.assertFalse(self.history.exists())
        unlinked = Library(self.root, None, self.history)
        self.assertEqual(unlinked.scan().state_error.key, "connect")
        with self.assertRaises(Refused):
            unlinked.commit(plan)

    def test_preview_deduplicates_without_touching_disk_and_undo_persists(self):
        paths = [self.video(f"{i}/play.mkv", str(i).encode()) for i in range(2)]
        scan = self.lib.scan()
        plan = self.lib.plan(scan.clips, "Forza", True)
        self.assertFalse((self.root / "Forza").exists())
        self.assertFalse(self.history.exists())
        self.assertEqual({m.target.name for m in plan.moves}, {"play.mkv", "play (1).mkv"})
        self.assertEqual(plan.moves[0].target.parent.name, scan.clips[0].modified[:7])
        self.lib.commit(plan)
        self.assertFalse(any(path.exists() for path in paths))
        self.assertEqual({m.target.read_bytes() for m in plan.moves}, {b"0", b"1"})
        reopened = Library(self.root, self.state, self.history)
        undo = reopened.undo_plan()
        self.assertEqual(len(undo.moves), 2)
        reopened.commit(undo)
        self.assertFalse(reopened.undo_plan().moves)
        self.assertEqual([path.read_bytes() for path in paths], [b"0", b"1"])

    def test_state_added_between_preview_and_apply(self):
        source = self.video("a.mkv")
        plan = self.lib.plan(self.lib.scan().clips, "Forza")
        self.write_state([{"src": source}])
        with self.assertRaisesRegex(Refused, "tracked"):
            self.lib.commit(plan)
        self.assertTrue(source.exists())

    def test_pending_obs_intent_blocks_preview_and_interrupts_batch(self):
        intent = self.state.with_name(self.state.name + ".intent")
        self.video("one.mkv")
        self.video("two.mkv")
        clips = self.lib.scan().clips
        plan = self.lib.plan(clips, "Rocket")
        intent.write_bytes(b"pending")
        self.assertEqual(self.lib.scan().state_error.key, "intent")
        with self.assertRaisesRegex(Refused, "intent"):
            self.lib.plan(clips, "Rocket")
        with self.assertRaisesRegex(Refused, "intent"):
            self.lib.commit(plan)
        intent.rename(self.home / "finished")

        def interleaved(kernel, handle, dst):
            _rename_handle(kernel, handle, dst)
            intent.write_bytes(b"another pending move")

        with patch("replay_library._rename_handle", side_effect=interleaved):
            with self.assertRaisesRegex(Refused, "intent"):
                self.lib.commit(plan)
        self.assertTrue(plan.moves[0].target.exists())
        self.assertTrue(plan.moves[1].source.exists())
        self.assertEqual(intent.read_bytes(), b"another pending move")
        with self.assertRaisesRegex(Refused, "intent"):
            self.lib.undo_plan()
        intent.rename(self.home / "finished-again")
        self.lib.commit(self.lib.undo_plan())
        self.assertTrue(all(c.path.exists() for c in clips))

    def test_collision_after_preview_and_after_preflight(self):
        source = self.video("a.mkv")
        plan = self.lib.plan(self.lib.scan().clips, "Forza")
        collision = self.video("Forza/a.mkv", b"existing")
        with self.assertRaisesRegex(Refused, "occupied"):
            self.lib.commit(plan)
        self.assertEqual(collision.read_bytes(), b"existing")
        self.assertTrue(source.exists())
        plan = self.lib.plan(filtered(self.lib.scan().clips, status="unclassified"), "Forza")
        def interleaved(kernel, handle, dst):
            dst.write_bytes(b"concurrent")
            with self.assertRaises(PermissionError):
                source.rename(self.root / "unexpected.mp4")
            _rename_handle(kernel, handle, dst)

        with patch("replay_library._rename_handle", side_effect=interleaved):
            with self.assertRaises(FileExistsError):
                self.lib.commit(plan)
        self.assertTrue(source.exists())
        self.assertEqual(plan.moves[0].target.read_bytes(), b"concurrent")
        self.assertFalse(self.lib.undo_plan().moves)

    def test_same_name_same_size_replacement_and_changed_undo(self):
        source = self.video("a.mp4", b"old")
        plan = self.lib.plan(self.lib.scan().clips, "Halo")
        source.rename(self.root / "kept.mp4")
        source.write_bytes(b"new")
        with self.assertRaisesRegex(Refused, "changed"):
            self.lib.commit(plan)
        self.assertEqual(source.read_bytes(), b"new")
        plan = self.lib.plan(filtered(self.lib.scan().clips, "a.mp4"), "Halo")
        self.lib.commit(plan)
        undo = self.lib.undo_plan()
        self.write_state([dict(src=plan.moves[0].target)])
        with self.assertRaisesRegex(Refused, "tracked"):
            self.lib.commit(undo)
        self.write_state([])
        source.write_bytes(b"later")
        with self.assertRaisesRegex(Refused, "occupied"):
            self.lib.commit(undo)
        source.rename(self.root / "later.mp4")
        plan.moves[0].target.write_bytes(b"modified")
        with self.assertRaisesRegex(Refused, "changed"):
            self.lib.commit(undo)
        self.assertEqual(plan.moves[0].target.read_bytes(), b"modified")

    def test_partial_failure_undo_and_history_limit(self):
        self.video("one.mp4")
        self.video("two.mp4")
        plan = self.lib.plan(self.lib.scan().clips, "Halo")
        def fail_second(kernel, handle, dst):
            if dst == plan.moves[1].target:
                raise PermissionError("locked")
            _rename_handle(kernel, handle, dst)

        with patch("replay_library._rename_handle", side_effect=fail_second):
            with self.assertRaises(PermissionError):
                self.lib.commit(plan)
        undo = self.lib.undo_plan()
        self.assertEqual(len(undo.moves), 1)
        self.lib.commit(undo)
        self.assertTrue(all(m.source.exists() for m in plan.moves))
        for n in range(22):
            self.lib.commit(self.lib.plan(self.lib.scan().clips, f"game{n}"))
        for _ in range(20):
            self.lib.commit(self.lib.undo_plan())
        self.assertFalse(self.lib.undo_plan().moves)
        self.assertTrue((self.root / "game1" / "one.mp4").is_file())

    def test_open_writer_blocks_move(self):
        source = self.video("recording 🎮.mkv")
        plan = self.lib.plan(self.lib.scan().clips, "Carrera")
        with source.open("ab") as recorder:
            with self.assertRaises(PermissionError):
                self.lib.commit(plan)
            recorder.write(b"still recording")
        self.assertEqual(source.read_bytes(), b"examplestill recording")
        self.assertFalse(plan.moves[0].target.exists())
        self.assertFalse(self.lib.undo_plan().moves)

    def test_unsafe_destinations_and_hard_links(self):
        source = self.video("a.mkv")
        os.link(source, self.root / "alias.mp4")
        self.assertEqual(len(filtered(self.lib.scan().clips, status="protected")), 2)
        for name in ("", "NUL", "con.txt", "A.", "a/b", r"..\out", "COM²", "LPT2", "foo:bar"):
            self.assertFalse(valid_folder(name))
            with self.assertRaises(Refused):
                self.lib.plan([], name)
        self.assertTrue(valid_folder("Fútbol 2026"))
        with self.assertRaises(Refused):
            self.lib.check_clip(self.home / "outside.mkv", ())

    def test_bilingual_window_preview(self):
        import tkinter as tk
        from library_window import Window

        self.video("clips/rápido.mkv")
        self.video("clips/final.mp4")
        root = tk.Tk()
        root.withdraw()
        failures = []
        root.report_callback_exception = lambda *failure: failures.append(failure)
        ui = Window(root)
        self.addCleanup(ui.close)

        def settle():
            end = time.monotonic() + 10
            while ui.busy and time.monotonic() < end:
                root.update()
                time.sleep(0.01)
            root.update()
            self.assertFalse(ui.busy)
            self.assertFalse(failures)

        ui.load(self.root, self.state, self.history)
        settle()
        before = ui.t("title")
        ui.toggle()
        self.assertEqual({before, ui.t("title")}, {"Library", "Biblioteca"})
        ui.query.set("RÁP")
        self.assertEqual(len(ui.matches), 1)
        ui.tree.selection_set("0")
        ui.destination.set("Rocket League")
        ui.preview()
        settle()
        dialog = next(child for child in root.winfo_children() if isinstance(child, tk.Toplevel))
        dialog.destroy()
        self.assertTrue((self.root / "clips" / "rápido.mkv").exists())
        self.assertFalse(self.history.exists())


if __name__ == "__main__":
    unittest.main()
