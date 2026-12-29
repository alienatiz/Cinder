"""Cinder public versions and the numeric ordering used by macOS and Sparkle."""
import re
import sys

VERSION_PATTERN = r'([1-9][0-9]?)\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)(?:-(beta(0|[1-9][0-9]?)?))?'
BRIDGE_VERSION = '1.1.0-beta0'
LEGACY_BETAS = {'1.1.0-beta', BRIDGE_VERSION}


def parse_version(version):
    match = re.fullmatch(VERSION_PATTERN, version)
    if not match:
        raise ValueError('Expected X.Y.Z, X.Y.Z-beta or X.Y.Z-betaN without leading zeros')
    major, minor, patch, beta, index = match.groups()
    stage = 99 if not beta else 0 if index is None else int(index) + 1
    if beta and stage >= 99:
        raise ValueError('Advance the patch version before beta98')
    return ('beta' if beta else 'stable'), f'{int(major) * 100 + int(minor)}.{patch}.{stage}'


def download_stems(version, sha, arch):
    """Public download first, followed by the exact name required by beta0."""
    channel, _ = parse_version(version)
    if not re.fullmatch('[0-9a-f]{40}', sha) or arch not in ('arm64', 'x86_64'):
        raise ValueError('Invalid release revision or architecture')
    if channel == 'stable':
        if arch != 'arm64':
            raise ValueError('Intel packages require a beta release')
        legacy = f'Cinder-v{version}-arm64'
    else:
        suffix = 'x86_64-experimental' if arch == 'x86_64' else arch
        legacy = f'Cinder-staging-{version}-{sha[:7]}-{suffix}'
    if version in LEGACY_BETAS:
        return (legacy,)
    return (f'Cinder-{version}-{arch}', legacy)


def read_identity(root):
    version = (root / 'VERSION').read_text(encoding='utf-8').strip()
    channel, build = parse_version(version)
    fields = dict(re.findall(r'^([A-Z_]+)="([^"$]+)"$', (root / 'Build-Identity.sh').read_text(), re.M))
    return dict(fields, PUBLIC_VERSION=version, MARKETING_VERSION=version.split('-')[0],
                BUILD_VERSION=build, RELEASE_CHANNEL=channel, APP_NAME='Cinder (Beta)' if channel == 'beta' else 'Cinder')


if __name__ == '__main__':
    try:
        print(parse_version(sys.argv[1])[1])
    except ValueError as error:
        sys.exit(str(error))
