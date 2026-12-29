"""Render a reviewed multilingual GitHub draft using the packaged revision."""
import argparse
from datetime import datetime
import os
from pathlib import Path
import re

from release_history import commit_links
from release_version import download_stems, parse_version

DOCS = Path(__file__).resolve().parents[1] / 'Docs'


def translations(path):
    header, *parts = path.read_text(encoding='utf-8').strip().split('\n## ')
    sections = {}
    for part in parts:
        lang, _, text = part.partition('\n')
        if lang in sections or not text.strip():
            raise ValueError(f'Empty or repeated {lang} section in {path.name}')
        sections[lang] = text.strip()
    if set(sections) != {'en', 'ko', 'ja'}:
        raise ValueError(f'Expected en, ko and ja in {path.name}')
    return header.strip(), sections


def read_notes(path, version):
    header, sections = translations(path)
    title, _, history = header.partition('\n\n')
    if title != f'# {version}' or not history.startswith('Previous commit '):
        raise ValueError(f'Review Docs/{path.name} for the selected version and previous commit')

    notes = {}
    counts = set()
    for lang, section in sections.items():
        text, _, install = section.partition('\n### Installation\n')
        intro, _, changes = text.strip().rpartition('\n\n')
        lines = changes.splitlines()
        if (not intro.strip() or not install.strip() or not 2 <= len(lines) <= 4
                or not all(line.startswith('- ') and line[2:].strip() for line in lines)):
            raise ValueError(f'Expected an introduction, 2–4 changes and installation notes for {lang}')
        counts.add(len(lines))
        notes[lang] = (intro, changes, install.strip())
    if len(counts) != 1:
        raise ValueError('Changelog counts differ between languages')
    return notes, history


def read_features(*, stable=False):
    _, sections = translations(DOCS / 'RELEASE-FEATURES.md')
    counts = set()
    for lang, text in sections.items():
        shared, _, preview = text.partition('\n### Beta\n')
        sections[lang] = shared.strip()
        if not stable and preview.strip():
            sections[lang] += '\n' + preview.strip()
        groups = re.split(r'^\*\*.+\*\*$', sections[lang], flags=re.M)
        sizes = tuple(group.count('\n- ') for group in groups[1:])
        if len(sizes) != 3 or not all(sizes):
            raise ValueError(f'Expected three feature groups for {lang}')
        counts.add(sizes)
    if len(counts) != 1:
        raise ValueError('Feature counts differ between languages')
    return sections


def details(title, body):
    return f'<details>\n<summary>{title}</summary>\n\n{body}\n\n</details>'


def render(env, *, stable=False):
    version = env['VERSION']
    path = DOCS / ('RELEASE-DRAFT.md' if stable else 'PRERELEASE.md')
    notes, history = read_notes(path, version)
    tag = env['RELEASE_TAG' if stable else 'TEST_TAG']
    if (parse_version(version)[0] == 'stable') != stable or (stable and tag != version):
        raise ValueError('The release channel or tag does not match the public version')
    features = read_features(stable=stable)
    build_date = env['BUILD_DATE']
    datetime.strptime(build_date, '%Y-%m-%d %H:%M UTC')
    repo = f"{env['GITHUB_SERVER_URL']}/{env['GH_REPO']}"
    sha = env['GITHUB_SHA']
    source = f'{repo}/blob/{sha}'
    files = f'{repo}/releases/download/{tag}'

    def package(label, filename, arch):
        if filename != download_stems(version, sha, arch)[0]:
            raise ValueError(f'Unexpected {arch} download name')
        base = f'{files}/{filename}'
        return f'- **{label}** — [DMG]({base}.dmg) or [ZIP]({base}.zip)'

    downloads = [package('Apple Silicon (macOS 14+)', env['ARM_ARTIFACT'], 'arm64')]
    install = {
        'en': ('- Remove earphones and lower Mac and DAC volume. Reset uses saved gain, including 0 dB, or −30 dB. '
               f'[Installation guide]({source}/Docs/INSTALLING.md)'),
        'ko': '이어폰을 빼고 Mac과 DAC의 음량을 낮추세요. 게인을 초기화하면 저장한 값이 적용되며 기본값이 없으면 −30 dB로 돌아갑니다.',
        'ja': 'イヤホンを外し、Mac と DAC の音量を下げてください。ゲインのリセット時は保存値を使い、未設定なら −30 dB に戻ります。',
    }
    intel = not stable and bool(env.get('INTEL_ARTIFACT'))
    if intel:
        downloads.append(package('Intel Beta (macOS 14–26)', env['INTEL_ARTIFACT'], 'x86_64'))
        install['en'] += (f'\n- [Intel Beta]({source}/Docs/INSTALLING-INTEL.md) was tested only under Rosetta. '
                          'It moves to Legacy when macOS 28 ships.')
        install['ko'] += ' Intel 베타는 Rosetta에서만 확인했으며 macOS 28 출시 시 레거시로 전환합니다.'
        install['ja'] += 'Intel ベータ版は Rosetta でのみ検証済みです。macOS 28 の公開時にレガシー版へ移行します。'

    downloads.append(f'- [SHA256SUMS]({files}/SHA256SUMS)')

    def localized(lang, title, feature_title, guide):
        intro, changes, steps = notes[lang]
        return details(title, '\n\n'.join([
            intro, changes, details(feature_title, features[lang]), steps, install[lang],
            f'[{guide}]({source}/Docs/Locales/README.{lang}.md)',
        ]))

    intro, changes, steps = notes['en']
    channel = 'Stable' if stable else 'Beta'
    targets = 'arm64' + (' and x86_64 (tested with Rosetta)' if intel else '')
    guides = [f'- **Channel:** {channel}', f'- **Architecture:** {targets}']
    if env.get('BUILD_TOOLS'):
        guides.append(f"- **Built with:** {env['BUILD_TOOLS']}")
    guides.extend([
        '- **App signing:** ad hoc, no Apple notarization',
        f'- **Commit:** [`{sha[:7]}`]({repo}/commit/{sha})',
        f"- [Test logs]({repo}/actions/runs/{env['GITHUB_RUN_ID']})",
        f'- [User guide]({source}/README.md)',
    ])
    if not stable:
        guides.append(f'- [Terminal guide]({source}/Docs/TERMINAL.md)')
    guides.append(f'- [Release notes]({source}/RELEASE-NOTES.md)')
    body = '\n\n'.join([
        f'- **Version:** {version}\n- **Build date:** {build_date}',
        intro, details('All features in this version', features['en']),
        '## Downloads', '\n'.join(downloads),
        '## Changelog', changes,
        localized('ko', '한국어', '전체 기능', '사용 설명서'),
        localized('ja', '日本語', 'すべての機能', '使い方'),
        details('Installation and updates', steps + '\n' + install['en']),
        details(*commit_links(repo, sha, history)),
        details('Guides and build details', '\n'.join(guides)),
        f'- [All versions]({repo}/blob/dev/Docs/RELEASES.md)\n- [Report a problem]({repo}/issues)',
    ])
    if '|' in body or ' · ' in body or len(body) > 9900:
        raise ValueError('Shorten the draft for the release list and remove inline separators')
    return body


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stable', action='store_true', help='Use the stable release notes and package')
    print(render(os.environ, stable=parser.parse_args().stable))
