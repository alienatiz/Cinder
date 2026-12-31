"""Prepare a private launcher for GUI and CLI checks of an existing Intel beta."""
import argparse
import platform
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
NAME = 'Cinder (Rosetta Test)'
BUNDLE_ID = 'local.chu.cinder.rosetta-test'
SETTINGS = 'CinderRosettaTest'
EXECUTABLE = Path('Contents/MacOS/Cinder')
PLIST = Path('Contents/Info.plist')

LAUNCHER = f'''#!/bin/sh
set -eu
base="$(CDPATH= cd "$(/usr/bin/dirname "$0")" && pwd -P)"
app="$base/{NAME}.app"
/usr/bin/codesign --verify --strict -R='identifier "{BUNDLE_ID}"' "$app"
export HOME="$base/home" CFFIXED_USER_HOME="$base/home" TMPDIR="$base/tmp/"
export PATH="$HOME/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
exec "$app/{EXECUTABLE}" "$@"
'''


def check_source(source):
    for path in (PLIST, EXECUTABLE):
        if not (source / path).is_file() or (source / path).resolve(strict=True) != source / path:
            raise ValueError('Expected regular Cinder bundle files.')
    info = plistlib.loads((source / PLIST).read_bytes())
    expected = dict(CFBundleIdentifier='local.chu.cinder', CFBundleExecutable='Cinder',
                    CinderReleaseChannel='beta', LSArchitecturePriority=['x86_64'])
    if (any(info.get(k) != v for k, v in expected.items()) or 'CinderWidgetGroup' in info
            or (source / 'Contents/PlugIns').exists()):
        raise ValueError('Expected a packaged Intel beta without widgets.')
    arch = subprocess.check_output(['/usr/bin/lipo', '-archs', source / EXECUTABLE], text=True)
    if arch.strip() != 'x86_64':
        raise ValueError('Expected an x86_64-only executable.')
    subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict',
                    '-R=identifier "local.chu.cinder"', source], check=True)
    return info


def prepare(source, scratch):
    source = source.resolve(strict=True)
    info = check_source(source)
    scratch.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix='rosetta-', dir=scratch))
    try:
        app = run / f'{NAME}.app'
        subprocess.run(['/usr/bin/ditto', source, app], check=True)
        info.update(CFBundleName=NAME, CFBundleDisplayName=NAME, CFBundleIdentifier=BUNDLE_ID,
                    CinderSettingsDirectory=SETTINGS)
        # Disable installation from production feeds on the re-signed copy.
        info.pop('SUPublicEDKey', None)
        (app / PLIST).write_bytes(plistlib.dumps(info))
        subprocess.run(['/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none',
                        '--identifier', BUNDLE_ID, app], check=True)
        subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict',
                        f'-R=identifier "{BUNDLE_ID}"', app], check=True)
        (run / 'home').mkdir()
        (run / 'tmp').mkdir()
        launcher = run / 'cinder'
        launcher.write_text(LAUNCHER)
        launcher.chmod(0o700)
        return launcher
    except BaseException:
        shutil.rmtree(run)
        raise


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path, nargs='?',
                        default=ROOT / 'dist/intel-experimental/Cinder (Beta).app')
    args = parser.parse_args()
    if platform.system() != 'Darwin' or platform.machine() != 'arm64':
        parser.error('Run from a native Apple Silicon terminal.')
    try:
        print(prepare(args.app, ROOT / '.build'))
    except (OSError, ValueError, plistlib.InvalidFileException, subprocess.CalledProcessError) as error:
        parser.error(str(error))
