from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'Tools'))
import rosetta_test as rosetta


class RosettaTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory(prefix="Kim's Intel check ")
        self.addCleanup(work.cleanup)
        self.root = Path(work.name).resolve()
        self.source = self.root / 'Cinder (Beta).app'
        self.scratch = self.root / 'runs'
        binary = self.source / rosetta.EXECUTABLE
        binary.parent.mkdir(parents=True)
        binary.write_text('#!/bin/sh\nprintf "%s\\n" "$0" "$HOME" "$CFFIXED_USER_HOME" "$TMPDIR" "$@"\n')
        binary.chmod(0o755)
        self.info = self.source / rosetta.PLIST
        self.metadata = dict(CFBundleName='Cinder (Beta)', CFBundleDisplayName='Cinder (Beta)',
                             CFBundleExecutable='Cinder', CFBundleIdentifier='local.chu.cinder',
                             CinderReleaseChannel='beta', LSArchitecturePriority=['x86_64'],
                             CinderSettingsDirectory='Swinder', SUPublicEDKey='key',
                             CinderPublicVersion='1.1.0-beta1', CinderSourceRevision='a' * 40)
        self.info.write_bytes(plistlib.dumps(self.metadata))

    def prepare(self, arch='x86_64', fail_signing=False):
        def mac_tool(command, check):
            self.assertTrue(check)
            if command[0] == '/usr/bin/ditto':
                shutil.copytree(*command[1:])
            else:
                self.assertEqual(command[0], '/usr/bin/codesign')
                if '--sign' in command:
                    self.assertNotEqual(command[-1], self.source)
                    if fail_signing:
                        raise subprocess.CalledProcessError(1, command)

        with patch.object(subprocess, 'check_output', return_value=arch), \
                patch.object(subprocess, 'run', side_effect=mac_tool):
            return rosetta.prepare(self.source, self.scratch)

    def test_only_copy_gets_test_identity_and_private_storage(self):
        original = self.info.read_bytes()
        launcher = self.prepare()
        self.assertNotEqual(launcher.parent, self.prepare().parent)
        app = launcher.parent / 'Cinder (Rosetta Test).app'
        info = plistlib.loads((app / rosetta.PLIST).read_bytes())
        self.assertEqual(info['CFBundleIdentifier'], 'local.chu.cinder.rosetta-test')
        self.assertEqual(info['CFBundleDisplayName'], app.stem)
        self.assertEqual(info['CFBundleName'], app.stem)
        self.assertEqual(info['CinderSettingsDirectory'], 'CinderRosettaTest')
        self.assertNotIn('SUPublicEDKey', info)
        for key in ('CinderPublicVersion', 'CinderSourceRevision', 'CinderReleaseChannel'):
            self.assertEqual(info[key], self.metadata[key])
        self.assertEqual(original, self.info.read_bytes())

    def test_gui_and_cli_use_same_copy_and_home_and_require_valid_signature(self):
        launcher = self.prepare()
        run = launcher.parent
        binary = run / 'Cinder (Rosetta Test).app' / rosetta.EXECUTABLE
        script = launcher.read_text()
        self.assertIn('identifier "local.chu.cinder.rosetta-test"', script)
        launcher.write_text(script.replace('/usr/bin/codesign', '/usr/bin/true'))
        for args in [[], ['ui', 'quick'], ['status'], ['set-dac', "Kim's USB DAC"]]:
            output = subprocess.check_output([launcher, *args], text=True, cwd=self.root)
            self.assertEqual(output.splitlines(), [str(binary), str(run / 'home'), str(run / 'home'),
                                                   str(run / 'tmp') + '/', *args])
        launcher.write_text(script.replace('/usr/bin/codesign', '/usr/bin/false'))
        result = subprocess.run([launcher, '--version'], capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, b'')

    def test_rejects_other_apps_architectures_and_widgets_before_copying(self):
        for change in [dict(CFBundleIdentifier='other'), dict(LSArchitecturePriority=['arm64']),
                       dict(CinderReleaseChannel='stable'), dict(CinderWidgetGroup='shared')]:
            self.info.write_bytes(plistlib.dumps(dict(self.metadata, **change)))
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.prepare()
        self.info.write_bytes(plistlib.dumps(self.metadata))
        with self.assertRaises(ValueError):
            self.prepare(arch='arm64')
        self.assertFalse(self.scratch.exists())

    def test_failed_signing_leaves_no_launcher(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.prepare(fail_signing=True)
        self.assertEqual(list(self.scratch.iterdir()), [])
        self.assertEqual(plistlib.loads(self.info.read_bytes()), self.metadata)

    def test_linked_metadata_cannot_overwrite_original(self):
        original = self.info.rename(self.root / 'original.plist')
        self.info.symlink_to(original)
        with self.assertRaises(ValueError):
            self.prepare()
        self.assertFalse(self.scratch.exists())
        self.assertEqual(plistlib.loads(original.read_bytes()), self.metadata)
