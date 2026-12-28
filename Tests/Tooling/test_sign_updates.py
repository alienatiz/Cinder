from pathlib import Path
import hashlib
import importlib.util
import plistlib
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('sign_updates', ROOT / 'Tools/Sign-Updates.py')
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class SigningTests(unittest.TestCase):
    def test_only_exact_build_and_architecture_with_matching_checksum(self):
        identity = dict(PUBLIC_VERSION='1.1.0-beta0', BUILD_VERSION='101.0.1', RELEASE_CHANNEL='beta',
                        BUNDLE_ID='test', APP_NAME='Cinder', SPARKLE_PUBLIC_KEY='key', MINIMUM_MACOS='14.0')
        sha = 'a' * 40
        with tempfile.TemporaryDirectory() as directory:
            for arch, suffix in [('arm64', 'arm64'), ('x86_64', 'x86_64-experimental')]:
                file = Path(directory) / f'Cinder-staging-1.1.0-beta0-aaaaaaa-{suffix}.zip'
                info = dict(CFBundleIdentifier='test', CinderPublicVersion='1.1.0-beta0', CFBundleVersion='101.0.1',
                            CinderSourceRevision=sha, CinderReleaseChannel='beta', LSArchitecturePriority=[arch],
                            SUPublicEDKey='key', LSMinimumSystemVersion='14.0')
                with zipfile.ZipFile(file, 'w') as archive:
                    archive.writestr('Cinder.app/Contents/Info.plist', plistlib.dumps(info))
                digest = hashlib.sha256(file.read_bytes()).hexdigest()
                file.with_suffix('.zip.sha256').write_text(f'{digest}  {file.name}\n')
                self.assertEqual(tool.checked_tag(file, identity, sha), 'test-1.1.0-beta0-aaaaaaa')
                for key in ['SPARKLE_PUBLIC_KEY', 'BUILD_VERSION']:
                    with self.assertRaises(ValueError):
                        tool.checked_tag(file, dict(identity, **{key: '9.0.0'}), sha)
                with self.assertRaises(ValueError):
                    tool.checked_tag(file, identity, 'a' * 39 + 'b')
                file.write_bytes(b'changed')
                with self.assertRaises(ValueError):
                    tool.checked_tag(file, identity, sha)
