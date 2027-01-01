"""Check the offline release using a disposable copy of the project."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile


ROOT = Path(__file__).resolve().parents[1]


class ReleaseTest(unittest.TestCase):
    def test_clean_rebuildable_release(self):
        with tempfile.TemporaryDirectory(prefix='rr-release-') as folder:
            project = Path(folder) / 'project'
            expected = {'build.py',
                        'README.md', 'README.es.md', 'CHANGELOG.md', 'LICENSE', 'docs/START.md',
                        '.github/workflows/windows.yml', 'docs/GUIDE.md', 'docs/GUIDE.es.md',
                        '.github/releases/v3.7.1.md',
                        'tests/performance/compare.py', 'tests/performance/test_compare.py',
                        'tests/performance/observe.lua', 'tests/performance/contention.py',
                        'tests/performance/README.md', 'tests/fpsdual/loopback.py',
                        'tests/fpsdual/test_loopback.py',
                        'docs/brand/replayroute-icon.png'}
            for pattern in ('src/*.lua', 'tests/test_*.lua', 'tests/native_json_adapter.lua',
                            'tests/*.py',):
                expected.update(p.relative_to(ROOT).as_posix() for p in ROOT.glob(pattern)
                                if not p.name.endswith('.original.lua') and p.name != 'test_build_library.py')
            for name in expected:
                target = project / name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / name, target)
            (project / 'library').mkdir()
            for private in ('library/replay_library.py', 'build_library.py', 'tests/test_build_library.py',
                            'FPSDual.lua', 'tests/performance/session.jsonl', 'tests/fpsdual/local.lua',
                            'obs_organizer_state.json', 'CONTEXTO.md', 'src/backup.original.lua',
                            'docs/notes.md', 'library/screenshot.png', 'tests/draft.py'):
                (project / private).write_text('private', encoding='utf-8')
            subprocess.run([sys.executable, 'build.py', '--release'], cwd=project, check=True)
            archive, = (project / 'dist').glob('*-source.zip')
            core = archive.with_name(archive.name.replace('-source.zip', '.zip'))
            self.assertEqual(core.stem, 'ReplayRoute-3.7.1')
            self.assertCountEqual((project / 'dist').glob('*.zip'), [core, archive])
            with zipfile.ZipFile(core) as package:
                self.assertIsNone(package.testzip())
                self.assertIn(b'ReplayRoute 3.7.1', package.read(core.stem + '/obs_replay_organizer.lua'))
                self.assertIn(b'rr_fix_tail=false', package.read(core.stem + '/obs_replay_organizer.lua'))
                self.assertCountEqual(package.namelist(), [core.stem + '/' + f for f in
                                      ('obs_replay_organizer.lua', 'LICENSE', 'docs/START.md')])
                self.assertEqual(package.read(core.stem + '/obs_replay_organizer.lua'),
                                 (project / 'dist/obs_replay_organizer.lua').read_bytes())
            expected.add('obs_replay_organizer.lua')
            with zipfile.ZipFile(archive) as package:
                self.assertCountEqual(package.namelist(), [archive.stem + '/' + f for f in expected])
                package.extractall(folder)
            unpacked = Path(folder) / archive.stem
            subprocess.run([sys.executable, 'build.py', '--check'], cwd=unpacked, check=True)
            self.assertEqual((unpacked / 'obs_replay_organizer.lua').read_bytes(),
                             (project / 'dist/obs_replay_organizer.lua').read_bytes())
