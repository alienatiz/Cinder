"""Validate CI branch/tag intent before building or preparing a release draft.

No branches, tags or releases are created by this script. Draft checks use
GitHub CLI to read existing releases and verify update compatibility.
"""
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'Tools'))
from release_version import (BRIDGE_VERSION, DUAL_NAME_BETA, LEGACY_BETAS, download_stems,
                             is_public_beta_series, parse_version)


def read_checksums(manifest):
    entries = {}
    for line in manifest.read_text(encoding='ascii').splitlines():
        match = re.fullmatch(r'([0-9a-f]{64})  (Cinder-[A-Za-z0-9._-]+\.(?:dmg|zip))', line)
        if not match or match[2] in entries:
            raise ValueError('Invalid or duplicate SHA256SUMS entry')
        entries[match[2]] = match[1]
    return entries


def verify_checksum(path, aliases=()):
    manifest = path.with_name('SHA256SUMS')
    if manifest.exists():
        entries = read_checksums(manifest)
        expected = entries.get(path.name)
        if any(entries.get(name) != expected for name in aliases):
            raise ValueError(f'Checksum mismatch for compatibility copy of {path.name}')
    else:
        # Older downloads and the original Actions artifacts have per-file checksums.
        entries = read_checksums(path.with_name(path.name + '.sha256'))
        expected = entries.get(path.name) if len(entries) == 1 else None
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        while chunk := stream.read(1024 * 1024):
            digest.update(chunk)
    if not path.stat().st_size or expected != digest.hexdigest():
        raise ValueError(f'Checksum mismatch or empty file: {path.name}')
    return expected


def prepare_downloads(directory, output, env):
    """Stage only verified packages and a single checksum list for the draft."""
    packages = {'arm64': env['ARM_ARTIFACT']}
    if env.get('INTEL_ARTIFACT'):
        packages['x86_64'] = env['INTEL_ARTIFACT']
    downloads = {}
    for arch, name in packages.items():
        primary, *aliases = download_stems(env['VERSION'], env['GITHUB_SHA'], arch)
        if name != primary:
            raise ValueError(f'Expected {primary} for {arch}')
        for suffix in ('.dmg', '.zip'):
            path = directory / (primary + suffix)
            digest = verify_checksum(path)
            downloads[path.name] = (path, digest)
            for alias in aliases:
                downloads[alias + suffix] = (path, digest)
    output.mkdir()
    with (output / 'SHA256SUMS').open('x', encoding='ascii') as manifest:
        for name, (path, digest) in sorted(downloads.items()):
            os.link(path, output / name)
            manifest.write(f'{digest}  {name}\n')


def release_tag(version, sha):
    parse_version(version)
    if version in LEGACY_BETAS:
        return f'test-{version}-{sha[:7]}'
    return version


def check_public_beta(version):
    if not is_public_beta_series(version):
        raise ValueError(f'{version} is ineligible for a public beta. Disable the draft option '
                         'to test internally, then release the reviewed stable version from main.')


def build_plan(version, ref, event, base_ref, sha, on_main=False, *, test_release=False,
               intel_experimental=False):
    release_channel, build = parse_version(version)
    if not re.fullmatch(r'[0-9a-f]{40}', sha):
        raise ValueError('Invalid commit identity')
    prerelease = release_channel == 'beta'
    if ref.startswith('refs/tags/'):
        if event not in {'push', 'workflow_dispatch'}:
            raise ValueError('Release tags require a push or explicit dispatch')
        if prerelease or ref != f'refs/tags/{release_tag(version, sha)}':
            raise ValueError('Expected a tag matching the stable VERSION exactly')
        if not on_main:
            raise ValueError('Release commit must already be on origin/main')
        channel = 'release'
    else:
        if event == 'pull_request':
            if not re.fullmatch(r'refs/pull/[1-9]\d*/merge', ref):
                raise ValueError('Expected a pull request merge ref')
            branch = base_ref
        elif event in {'push', 'workflow_dispatch', 'local'} and ref.startswith('refs/heads/'):
            branch = ref.removeprefix('refs/heads/')
        else:
            raise ValueError('Unsupported build event or ref')
        if branch not in {'dev', 'beta', 'main'}:
            raise ValueError('Builds target dev, beta or main only')
        if branch in {'dev', 'beta'} and not prerelease:
            raise ValueError('dev and beta require a beta version')
        if branch == 'main' and prerelease:
            raise ValueError('main is reserved for reviewed stable versions')
        channel = ('staging' if event == 'workflow_dispatch' else
                   'review' if event == 'pull_request' else
                   'candidate' if branch == 'main' else branch)
    if channel in ('staging', 'release'):
        artifact = download_stems(version, sha, 'arm64')[0]
    else:
        artifact = f'Cinder-{channel}-{version}-{sha[:7]}-arm64'
    result = {'version': version, 'build': build, 'channel': channel, 'artifact': artifact}
    if intel_experimental or (test_release and version in {BRIDGE_VERSION, DUAL_NAME_BETA}):
        if event != 'workflow_dispatch' or ref != 'refs/heads/beta':
            raise ValueError('Intel Beta packages require a manual beta build')
        result['intel_artifact'] = download_stems(version, sha, 'x86_64')[0]
    if test_release:
        if event != 'workflow_dispatch' or ref != 'refs/heads/beta':
            raise ValueError('Test release drafts require a manual beta build')
        check_public_beta(version)
        result['test_tag'] = release_tag(version, sha)
    return result


def check_beta_cycle(version, critical_fix):
    base, _, index = version.partition('-beta')
    if index and int(index) >= 3 and not critical_fix.strip():
        raise ValueError(f'{base} already allows three follow-up betas. Describe the critical bug '
                         'that needs another beta.')


def check_existing(version, tag, tags):
    prefix = f'test-{version}-'
    if any(other != tag and (other == version or other.startswith(prefix)) for other in tags):
        raise ValueError(f'{version} already has another release. Use the next public version.')


def github_releases():
    pages = json.loads(subprocess.check_output(
        ['gh', 'api', '--paginate', '--slurp', 'repos/{owner}/{repo}/releases?per_page=100'],
        cwd=ROOT, text=True))
    return [release for page in pages for release in page]


def check_beta_draft(version, tag, releases):
    check_public_beta(version)
    base = version.partition('-beta')[0]
    for release in releases:
        if (release['tag_name'] == base and not release['draft'] and not release['prerelease']
                and release['published_at']):
            raise ValueError(f'{base} already shipped. Its public beta series is closed.')
    check_existing(version, tag, (release['tag_name'] for release in releases))


def check_bridge(releases, refs):
    """Older apps need the last legacy beta to discover version-only tags."""
    for release in releases:
        sha = release['target_commitish']
        tag = release['tag_name']
        if (release['draft'] or not release['prerelease'] or not release.get('published_at')
                or not re.fullmatch(r'[0-9a-f]{40}', sha)
                or tag != release_tag(BRIDGE_VERSION, sha) or refs.get(tag) != sha):
            continue
        names = {a['name'] for a in release['assets'] if a['state'] == 'uploaded' and a['size'] > 0}
        prefix = f'Cinder-staging-{BRIDGE_VERSION}-{sha[:7]}'
        if all(f'{prefix}-{arch}.{ext}' in names for arch in ('arm64', 'x86_64-experimental')
               for ext in ('dmg', 'zip', 'xml')):
            return
    raise ValueError(f'Publish {BRIDGE_VERSION} with both update feeds on beta before using short tags')


def check_tracked_files(paths):
    local_names = {'AGENTS.md', 'CHATGPT-HANDOFF.md', 'NATIVE-VALIDATION.json',
                   'DEVELOPMENT-TREE-VALIDATION.json'}
    local_records = {'Docs/Audio/DEVICE-VALIDATION.md', 'Docs/Audio/PRESET-MUSIC-VALIDATION.json'}
    if any(Path(path).name in local_names or path.startswith('Docs/History/')
           or path in local_records for path in paths):
        raise ValueError('Local instructions, handoff notes and execution records must remain untracked')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True).strip()


def check_release_commit(version, ref, event, subject):
    beta_run = ref == 'refs/heads/beta' and event == 'workflow_dispatch'
    if ref.startswith('refs/tags/') or beta_run:
        expected = f'Prepare {version}'
        if beta_run and parse_version(version)[0] == 'beta' and subject == f'{expected} revision':
            return
        if subject != expected:
            alternative = f' or "{expected} revision"' if beta_run else ''
            raise ValueError(f'Build the reviewed release commit with subject "{expected}"{alternative}')


def main():
    spec = importlib.util.spec_from_file_location('source_validation', ROOT / 'Tools/Validate-Source.py')
    validator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(validator)
    identity = validator.validate(ROOT)
    version = identity['version']
    check_tracked_files(git('ls-files', '-z').split('\0'))
    ref = os.environ.get('GITHUB_REF') or git('symbolic-ref', 'HEAD')
    check_release_commit(version, ref, os.environ.get('GITHUB_EVENT_NAME'), git('log', '-1', '--format=%s'))
    sha = git('rev-parse', 'HEAD')
    on_main = False
    if ref.startswith('refs/tags/'):
        on_main = subprocess.run(
            ['git', 'merge-base', '--is-ancestor', 'HEAD', 'refs/remotes/origin/main'],
            cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        ).returncode == 0
    result = build_plan(version, ref, os.environ.get('GITHUB_EVENT_NAME', 'local'),
                        os.environ.get('GITHUB_BASE_REF', ''), sha, on_main,
                        test_release=os.environ.get('CINDER_TEST_RELEASE') == 'true',
                        intel_experimental=os.environ.get('CINDER_INTEL_EXPERIMENTAL') == 'true')
    if ref == 'refs/heads/beta' and os.environ.get('GITHUB_EVENT_NAME') == 'workflow_dispatch':
        check_beta_cycle(version, os.environ.get('CINDER_CRITICAL_FIX', ''))
    tag = result.get('test_tag')
    if tag or result['channel'] == 'release':
        releases = github_releases()
        if tag:
            check_beta_draft(version, tag, releases)
            check_existing(version, tag, git('tag', '--list', version, f'test-{version}-*').splitlines())
        if tag == version or result['channel'] == 'release':
            refs = git('tag', '--merged', 'refs/remotes/origin/beta', '--format=%(refname:short) %(objectname)',
                       '--list', f'test-{BRIDGE_VERSION}-*')
            check_bridge(releases, dict(line.split() for line in refs.splitlines()))
    output = ''.join(f'{key}={value}\n' for key, value in result.items())
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as stream:
            stream.write(output)
    print(output, end='')


if __name__ == '__main__':
    try:
        if sys.argv[1:] == ['--check-beta-draft']:
            releases = github_releases()
            check_beta_draft(os.environ['VERSION'], os.environ['TEST_TAG'], releases)
            for release in releases:
                print(release['tag_name'])
        elif len(sys.argv) == 4 and sys.argv[1] == '--prepare-downloads':
            prepare_downloads(Path(sys.argv[2]), Path(sys.argv[3]), os.environ)
        elif len(sys.argv) == 1:
            main()
        else:
            raise ValueError('Expected --check-beta-draft or --prepare-downloads INPUT OUTPUT')
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
