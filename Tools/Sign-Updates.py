"""Sign reviewed Cinder release ZIPs and produce one Sparkle feed per architecture."""
import argparse
import hashlib
import importlib.util
from pathlib import Path
import plistlib
import sys
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'Tools'))
from release_version import read_identity

BIN = ROOT / '.build/golden-gate-app/package/artifacts/sparkle/Sparkle/bin'
ACCOUNT = 'local.chu.cinder.updates'
NS = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
ET.register_namespace('sparkle', NS)
spec = importlib.util.spec_from_file_location('policy', ROOT / 'Tools/Check-Release.py')
policy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(policy)


def checked_tag(path, identity, revision):
    version = identity['PUBLIC_VERSION']
    beta = identity['RELEASE_CHANNEL'] == 'beta'
    tag = policy.release_tag(version, revision)
    ref = 'refs/heads/beta' if beta else f'refs/tags/{tag}'
    on_main = not beta and subprocess.run(
        ['git', 'merge-base', '--is-ancestor', revision, 'refs/remotes/origin/main'], cwd=ROOT
    ).returncode == 0
    plan = policy.build_plan(version, ref, 'workflow_dispatch', '', revision, on_main=on_main,
                             test_release=beta, intel_experimental=beta)
    if plan['build'] != identity['BUILD_VERSION']:
        raise ValueError('Unexpected bundle version')
    arch = 'arm64'
    if beta and path.name == plan['intel_artifact'] + '.zip':
        arch = 'x86_64'
    elif path.name != plan['artifact'] + '.zip':
        raise ValueError('Unexpected ZIP name for this revision')
    expected = path.with_suffix('.zip.sha256').read_text().split()
    if expected != [hashlib.sha256(path.read_bytes()).hexdigest(), path.name]:
        raise ValueError('ZIP checksum mismatch')
    with zipfile.ZipFile(path) as archive:
        name = identity['APP_NAME'] + '.app/Contents/Info.plist'
        if [p for p in archive.namelist() if p.endswith('.app/Contents/Info.plist') and
                p.count('/') == 2] != [name]:
            raise ValueError('Expected a single Cinder application')
        info = plistlib.loads(archive.read(name))
    required = dict(CFBundleIdentifier=identity['BUNDLE_ID'], CinderPublicVersion=version,
                    CFBundleName=identity['APP_NAME'], CFBundleDisplayName=identity['APP_NAME'],
                    CFBundleVersion=plan['build'], CinderSourceRevision=revision,
                    CinderReleaseChannel=identity['RELEASE_CHANNEL'], LSArchitecturePriority=[arch],
                    SUPublicEDKey=identity['SPARKLE_PUBLIC_KEY'], LSMinimumSystemVersion=identity['MINIMUM_MACOS'])
    if 'CinderWidgetGroup' in info or any(info.get(k) != v for k, v in required.items()):
        raise ValueError('ZIP metadata does not match this checkout')
    return tag


def sign(path, identity, revision):
    tag = checked_tag(path, identity, revision)
    signer = [BIN / 'sign_update', '--account', ACCOUNT]
    signature = subprocess.check_output([*signer, '-p', path], text=True).strip()
    subprocess.run([*signer, '--verify', path, signature], check=True)
    rss = ET.Element('rss', version='2.0')
    channel = ET.SubElement(rss, 'channel')
    ET.SubElement(channel, 'title').text = 'Cinder'
    ET.SubElement(channel, f'{{{NS}}}bundleIdentifier').text = identity['BUNDLE_ID']
    item = ET.SubElement(channel, 'item')
    ET.SubElement(item, 'title').text = 'Cinder ' + identity['PUBLIC_VERSION']
    for element, field in [('version', 'BUILD_VERSION'), ('shortVersionString', 'PUBLIC_VERSION'),
                           ('minimumSystemVersion', 'MINIMUM_MACOS')]:
        ET.SubElement(item, f'{{{NS}}}{element}').text = identity[field]
    url = f'https://github.com/alienatiz/Cinder/releases/download/{tag}/{path.name}'
    enclosure = ET.SubElement(item, 'enclosure', url=url, type='application/octet-stream',
                              length=str(path.stat().st_size))
    enclosure.set(f'{{{NS}}}edSignature', signature)
    feed = path.with_suffix('.xml')
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        draft = Path(tmp) / feed.name
        ET.ElementTree(rss).write(draft, encoding='utf-8', xml_declaration=True)
        subprocess.run([*signer, draft], check=True)
        subprocess.run([*signer, '--verify', draft], check=True)
        draft.replace(feed)
    print(f'{tag}  {feed}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archives', type=Path, nargs='+')
    args = parser.parse_args()
    settings = read_identity(ROOT)
    public = subprocess.check_output([BIN / 'generate_keys', '--account', ACCOUNT, '-p'], text=True).strip()
    if public != settings['SPARKLE_PUBLIC_KEY']:
        parser.error('This keychain does not hold the Cinder update key')
    for archive in args.archives:
        sign(archive, settings, policy.git('rev-parse', 'HEAD'))
