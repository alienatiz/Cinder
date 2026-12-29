from pathlib import Path
import hashlib
import importlib.util
import plistlib
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('sign_updates', ROOT / 'Tools/Sign-Updates.py')
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class SigningTests(unittest.TestCase):
    def check_feed(self, archive, identity, sha, tag, alias=None):
        # Exercise release validation and XML generation without a signing key.
        with patch.object(tool.subprocess, 'check_output', return_value='zip-signature\n'), \
                patch.object(tool.subprocess, 'run') as command, patch('builtins.print'):
            command.return_value.returncode = 0
            tool.sign(archive, identity, sha)

        self.check_enclosure(archive, identity, tag, archive.stem)
        if alias:
            self.check_enclosure(archive, identity, tag, alias)

    def check_enclosure(self, archive, identity, tag, stem):
        sparkle = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
        channel = ET.parse(archive.with_name(stem + '.xml')).find('channel')
        self.assertEqual(channel.findtext(sparkle + 'bundleIdentifier'), identity['BUNDLE_ID'])
        item, = channel.findall('item')
        self.assertEqual(item.findtext(sparkle + 'version'), identity['BUILD_VERSION'])
        self.assertEqual(item.findtext(sparkle + 'shortVersionString'), identity['PUBLIC_VERSION'])
        self.assertEqual(item.findtext(sparkle + 'minimumSystemVersion'), identity['MINIMUM_MACOS'])
        enclosure, = item.findall('enclosure')
        base = 'https://github.com/alienatiz/Cinder/releases/download'
        self.assertEqual(enclosure.get('url'), f'{base}/{tag}/{stem}.zip')
        self.assertEqual(enclosure.get('length'), str(archive.stat().st_size))
        self.assertEqual(enclosure.get(sparkle + 'edSignature'), 'zip-signature')

    @patch.object(tool.subprocess, 'run')
    def test_stable_bundle_uses_unsuffixed_name_and_the_same_identity(self, ancestry):
        ancestry.return_value.returncode = 0
        identity = dict(tool.read_identity(ROOT), PUBLIC_VERSION='1.1.0', RELEASE_CHANNEL='stable',
                        BUILD_VERSION='101.0.99', APP_NAME='Cinder')
        sha = 'a' * 40
        info = dict(CFBundleIdentifier=identity['BUNDLE_ID'], CinderPublicVersion='1.1.0',
                    CFBundleName='Cinder', CFBundleDisplayName='Cinder',
                    CFBundleVersion='101.0.99', CinderSourceRevision=sha, CinderReleaseChannel='stable',
                    LSArchitecturePriority=['arm64'], SUPublicEDKey=identity['SPARKLE_PUBLIC_KEY'],
                    LSMinimumSystemVersion=identity['MINIMUM_MACOS'])
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / 'Cinder-1.1.0-arm64.zip'
            with zipfile.ZipFile(file, 'w') as archive:
                archive.writestr('Cinder.app/Contents/Info.plist', plistlib.dumps(info))
            digest = hashlib.sha256(file.read_bytes()).hexdigest()
            file.with_name('SHA256SUMS').write_text(f'{digest}  {file.name}\n')
            self.check_feed(file, identity, sha, '1.1.0')
            self.assertEqual(list(file.parent.glob('*.xml')), [file.with_suffix('.xml')])
            for invalid in [dict(APP_NAME='Cinder (Beta)'), dict(BUNDLE_ID='different'), dict(BUILD_VERSION='101.0.1')]:
                with self.assertRaises(ValueError):
                    tool.checked_package(file, dict(identity, **invalid), sha)

    def test_only_exact_build_and_architecture_with_matching_checksum(self):
        for version, build, tag in [('1.1.0-beta0', '101.0.1', 'test-1.1.0-beta0-aaaaaaa'),
                                    ('1.1.0-beta1', '101.0.2', '1.1.0-beta1'),
                                    ('1.1.0-beta2', '101.0.3', '1.1.0-beta2')]:
            with self.subTest(version=version):
                self.check_beta_packages(version, build, tag)

    def check_beta_packages(self, version, build, tag):
        identity = dict(PUBLIC_VERSION=version, BUILD_VERSION=build, RELEASE_CHANNEL='beta',
                        BUNDLE_ID='test', APP_NAME='Cinder (Beta)', SPARKLE_PUBLIC_KEY='key', MINIMUM_MACOS='14.0')
        sha = 'a' * 40
        with tempfile.TemporaryDirectory() as directory:
            for arch, suffix in [('arm64', 'arm64'), ('x86_64', 'x86_64-experimental')]:
                legacy = f'Cinder-staging-{version}-aaaaaaa-{suffix}'
                alias = legacy if version == '1.1.0-beta1' else None
                stem = legacy if version == '1.1.0-beta0' else f'Cinder-{version}-{arch}'
                file = Path(directory) / (stem + '.zip')
                info = dict(CFBundleIdentifier='test', CinderPublicVersion=version, CFBundleVersion=build,
                            CFBundleName='Cinder (Beta)', CFBundleDisplayName='Cinder (Beta)',
                            CinderSourceRevision=sha, CinderReleaseChannel='beta', LSArchitecturePriority=[arch],
                            SUPublicEDKey='key', LSMinimumSystemVersion='14.0')

                def write_package(metadata):
                    with zipfile.ZipFile(file, 'w') as archive:
                        archive.writestr('Cinder (Beta).app/Contents/Info.plist', plistlib.dumps(metadata))
                    digest = hashlib.sha256(file.read_bytes()).hexdigest()
                    line = f'{digest}  {file.name}\n'
                    if version == '1.1.0-beta0':
                        file.with_suffix('.zip.sha256').write_text(line)
                    else:
                        if alias:
                            line += f'{digest}  {alias}.zip\n'
                        file.with_name('SHA256SUMS').write_text(f'{"a" * 64}  {stem}.dmg\n' + line)

                for key in ['CFBundleName', 'CFBundleDisplayName']:
                    write_package({**info, key: 'Cinder (Dev)'})
                    with self.assertRaisesRegex(ValueError, 'ZIP metadata'):
                        tool.checked_package(file, identity, sha)
                write_package(info)
                self.check_feed(file, identity, sha, tag, alias)
                if version == '1.1.0-beta2':
                    self.assertFalse((file.parent / (legacy + '.xml')).exists())
                if alias:
                    manifest = file.with_name('SHA256SUMS')
                    good = manifest.read_text()
                    primary = ''.join(good.splitlines(keepends=True)[:-1])
                    for bad in [primary, primary + f'{"0" * 64}  {alias}.zip\n']:
                        manifest.write_text(bad)
                        with self.assertRaisesRegex(ValueError, 'Checksum'):
                            tool.checked_package(file, identity, sha)
                    manifest.write_text(good)
                for key in ['SPARKLE_PUBLIC_KEY', 'BUILD_VERSION']:
                    with self.assertRaises(ValueError):
                        tool.checked_package(file, dict(identity, **{key: '9.0.0'}), sha)
                with self.assertRaises(ValueError):
                    tool.checked_package(file, identity, 'a' * 39 + 'b')
                file.write_bytes(b'changed')
                with self.assertRaises(ValueError):
                    tool.checked_package(file, identity, sha)

    def test_invalid_manifest_never_falls_back_to_a_valid_sidecar(self):
        with tempfile.TemporaryDirectory() as directory:
            package = Path(directory) / 'Cinder-1.1.0-beta2-arm64.zip'
            package.write_bytes(b'fixture')
            digest = hashlib.sha256(package.read_bytes()).hexdigest()
            line = f'{digest}  {package.name}\n'
            package.with_suffix('.zip.sha256').write_text(line)
            for content in ['', line * 2, line + 'bad', line.replace('arm64', 'x86_64'),
                            line.replace(digest, 'f' * 64), line.replace('  ', '  ../')]:
                with self.subTest(content=content), self.assertRaises(ValueError):
                    package.with_name('SHA256SUMS').write_text(content)
                    tool.policy.verify_checksum(package)
