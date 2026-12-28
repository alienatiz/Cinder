from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class BuildVariantTests(unittest.TestCase):
    def configure(self, *arguments, channel='dev'):
        return subprocess.run(
            ['bash', '-c', '''
set -euo pipefail
source ./Build-Identity.sh
source ./Check-Toolchain.sh
RELEASE_CHANNEL="$1"
shift
cinder_configure_app_build "$@"
printf '%s\\n' "$TARGET_ARCH" "$CINDER_APP_OUTPUT" "$CINDER_APP_SCRATCH" "$CINDER_INSTALL_GUIDE"
''', 'build-variant-test', channel, *arguments],
            cwd=ROOT, capture_output=True, text=True,
        )

    def test_terminal_button_uses_its_own_app_without_path_registration(self):
        with tempfile.TemporaryDirectory() as directory:
            contents = Path(directory) / "Kim's Cinder (Dev).app" / "Contents"
            script = contents / "Resources" / "Cinder.command"
            binary = contents / "MacOS" / "Cinder"
            script.parent.mkdir(parents=True)
            binary.parent.mkdir()
            binary.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            binary.chmod(0o755)
            subprocess.run(['install', '-m', '755', ROOT / 'Tools/Cinder.command', script], check=True)
            result = subprocess.run([script], cwd=directory, capture_output=True, text=True, check=True)
            self.assertEqual(result.stdout, 'cli\n')

    def test_default_keeps_official_arm64_output(self):
        result = self.configure()
        self.assertEqual(result.returncode, 0, result.stderr)
        architecture, output, scratch, guide = result.stdout.splitlines()
        self.assertEqual(architecture, 'arm64')
        self.assertEqual(Path(output), ROOT / 'dist')
        self.assertEqual(Path(scratch), ROOT / '.build/golden-gate-app')
        self.assertEqual(guide, 'Docs/INSTALLING.md')
        self.assertEqual(self.configure('native').stdout, result.stdout)

    def test_intel_cannot_replace_official_outputs_or_test_cache(self):
        native = self.configure().stdout.splitlines()
        result = self.configure('intel-experimental')
        self.assertEqual(result.returncode, 0, result.stderr)
        architecture, output, scratch, guide = result.stdout.splitlines()
        self.assertEqual(architecture, 'x86_64')
        self.assertNotEqual(output, native[1])
        self.assertNotEqual(scratch, native[2])
        self.assertEqual(Path(output), ROOT / 'dist/intel-experimental')
        self.assertEqual(guide, 'Docs/INSTALLING-INTEL.md')
        self.assertTrue((ROOT / guide).is_file())

    def test_intel_is_limited_to_development_channel(self):
        for channel in ['stable', 'alpha', 'beta', 'rc']:
            with self.subTest(channel=channel):
                result = self.configure('intel-experimental', channel=channel)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('require the dev channel', result.stderr)
                self.assertEqual(result.stdout, '')
        self.assertEqual(self.configure(channel='stable').returncode, 0)

    def test_pkg_rejects_unknown_or_combined_editions_before_building(self):
        for arguments in [('both',), ('cli', 'app'), ('',), ('intel-experimental',)]:
            with self.subTest(arguments=arguments):
                result = subprocess.run(['bash', 'Build-PKG.command', *arguments], cwd=ROOT,
                                        capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('[app|cli]', result.stderr)
                self.assertEqual(result.stdout, '')

    def test_invalid_options_fail_before_building(self):
        for script in ['Build-App.command', 'Build-DMG.command']:
            for arguments in [('x86',), ('x86_64',), ('intel-experimental', 'extra')]:
                with self.subTest(script=script, arguments=arguments):
                    result = subprocess.run(['bash', script, *arguments], cwd=ROOT,
                                            capture_output=True, text=True)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('variant', result.stderr)
                    self.assertEqual(result.stdout, '')


if __name__ == '__main__':
    unittest.main()
