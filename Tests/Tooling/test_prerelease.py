from pathlib import Path
import os
import re
import subprocess
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
import Prerelease
from release_version import is_public_beta_series


class PrereleaseTests(unittest.TestCase):
    def test_release_titles_use_only_the_public_version(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        for name in ('test-release', 'release'):
            job = workflow.split(f'\n  {name}:\n', 1)[1].split('\n  release:\n', 1)[0]
            self.assertIn('VERSION: ${{ needs.source.outputs.version }}', job)
            self.assertNotIn('BUILD_VERSION', job)
            self.assertEqual(re.findall(r'--title "([^"]*)"', job), ['$VERSION'])
            self.assertIn('path: build-artifacts', job)
            self.assertIn('release-assets/*', job)
            self.assertLess(job.index('Tools/Check-Release.py --prepare-downloads build-artifacts release-assets'),
                            job.index('gh release create'))

    def test_draft_uses_public_version_and_only_available_packages(self):
        notes = (ROOT / 'Docs/PRERELEASE.md').read_text()
        current = (ROOT / 'VERSION').read_text().strip()
        version = notes.splitlines()[0].removeprefix('# ')
        if is_public_beta_series(current):
            self.assertEqual(version, current)
        sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
        tag = f'test-{version}-{sha[:7]}' if version in ('1.1.0-beta', '1.1.0-beta0') else version
        prefix = f'Cinder-{version}' if tag == version else f'Cinder-staging-{version}-{sha[:7]}'
        for intel in ('', prefix + ('-x86_64' if tag == version else '-x86_64-experimental')):
            with self.subTest(intel=bool(intel)):
                env = dict(os.environ, VERSION=version, GITHUB_SHA=sha, GH_REPO='alienatiz/Cinder',
                           GITHUB_SERVER_URL='https://github.com', GITHUB_RUN_ID='12345678901',
                           BUILD_DATE='2026-01-01 12:34 UTC',
                           TEST_TAG=tag, ARM_ARTIFACT=prefix + '-arm64', INTEL_ARTIFACT=intel)
                body = subprocess.check_output(
                    [sys.executable, 'Tools/Prerelease.py'], cwd=ROOT, env=env, text=True)
                self.assert_release_layout(body, version, notes, sha)
                self.assertNotRegex(body, r'(?i)(?:build|빌드|ビルド)\s*\d+')
                self.assertIn('Cinder (Beta)', body)
                self.assertEqual('Intel' in body, bool(intel))
                self.assertEqual('x86_64' in body.split('<summary>Guides and build details</summary>')[1],
                                 bool(intel))
                for label in ('Intel Beta (macOS 14–26)', 'Intel 베타', 'Intel ベータ版',
                              'Legacy', '레거시', 'レガシー'):
                    self.assertEqual(label in body, bool(intel), label)
                self.assertEqual(body.count('macOS 28'), 3 if intel else 0)
                self.assertIn('CLI preview', body)
                self.assertNotIn('experimental', re.sub(r'https://[^ )]+', '', body))
                self.assertEqual(body.count('/releases/download/'), 5 if intel else 3)
                self.assertIn(f'/releases/download/{tag}/SHA256SUMS)', body)
                for name in filter(None, [env['ARM_ARTIFACT'], intel]):
                    for suffix in ['zip', 'dmg']:
                        self.assertIn(f'/releases/download/{tag}/{name}.{suffix})', body)

    def test_beta1_draft_links_only_to_short_names(self):
        path = ROOT / 'Docs/PRERELEASE.md'
        notes = Prerelease.read_notes(path, path.read_text().splitlines()[0][2:])
        sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
        version = '1.1.0-beta1'
        env = dict(VERSION=version, TEST_TAG=version, GITHUB_SHA=sha, GH_REPO='alienatiz/Cinder',
                   GITHUB_SERVER_URL='https://github.com', GITHUB_RUN_ID='123', BUILD_DATE='2026-01-01 12:34 UTC',
                   ARM_ARTIFACT='Cinder-1.1.0-beta1-arm64', INTEL_ARTIFACT='Cinder-1.1.0-beta1-x86_64')
        with patch.object(Prerelease, 'read_notes', return_value=notes):
            body = Prerelease.render(env)
            with self.assertRaisesRegex(ValueError, 'download name'):
                Prerelease.render(dict(env, ARM_ARTIFACT=f'Cinder-staging-{version}-{sha[:7]}-arm64'))
        self.assertEqual(body.count('/releases/download/'), 5)
        self.assertIn(f'/releases/download/{version}/SHA256SUMS)', body)
        for arch in ('arm64', 'x86_64'):
            for ext in ('dmg', 'zip'):
                self.assertIn(f'/releases/download/{version}/Cinder-{version}-{arch}.{ext})', body)

    def assert_release_layout(self, body, version, notes, sha):
        if version.startswith('1.1.0'):
            self.assertNotRegex(body, r'\b5\.5\.[01]\b')
        self.assertTrue(body.startswith(f'- **Version:** {version}\n- **Build date:** 2026-01-01 12:34 UTC\n\n'))
        self.assertNotIn('|', body)
        self.assertNotIn(' · ', body)
        self.assertLess(len(body), 10000)
        self.assertEqual(re.findall(r'^## (.+)$', body, re.M), ['Downloads', 'Changelog'])
        self.assertEqual(body.count('<details>'), 8)
        self.assertEqual(body.count('</details>'), 8)
        summaries = re.findall(r'<summary>(.+?)</summary>', body)
        self.assertEqual(summaries[:6], ['All features in this version', '한국어', '전체 기능',
                                        '日本語', 'すべての機能', 'Installation and updates'])
        self.assertEqual(summaries[-1], 'Guides and build details')
        self.assertLess(body.index(summaries[0]), body.index('## Downloads'))
        self.assertLess(body.index(notes.split('## en\n\n')[1].splitlines()[0]), body.index('## Downloads'))
        for section in notes.split('\n## ')[1:]:
            for line in section.splitlines()[1:]:
                if line.strip() and line != '### Installation':
                    self.assertIn(line, body)
        previous = re.search(r'^Previous commit (\w+)$', notes, re.M)[1]
        count = subprocess.check_output(['git', 'rev-list', '--count', f'{previous}..{sha}'],
                                        cwd=ROOT, text=True).strip()
        self.assertTrue(summaries[6].startswith(count + ' commit'))
        self.assertIn(f'/compare/{previous}...{sha}', body)
        details = body.split('<summary>Guides and build details</summary>')[1].split('</details>')[0]
        self.assertIn('Beta' if '-beta' in version else 'Stable', details)
        self.assertIn('arm64', details)
        self.assertIn('ad hoc', details)
        self.assertIn(f'[`{sha[:7]}`](', details)
        self.assertIn('/actions/runs/12345678901', body)
        self.assertIn('/commit/' + sha, body)
        self.assertIn(f'/blob/{sha}/RELEASE-NOTES.md', body)
        index = '[All versions](https://github.com/alienatiz/Cinder/blob/dev/Docs/RELEASES.md)'
        self.assertEqual(body.count(index), 1)
        self.assertNotIn('/blob/dev/', body.replace(index, ''))

    def test_reject_missing_or_inconsistent_highlights_and_features(self):
        path = ROOT / 'Docs/PRERELEASE.md'
        notes = path.read_text()
        version = notes.splitlines()[0][2:]
        for text in [notes.replace('## ja', '## ko'), notes.replace('### Installation', '### Test', 1),
                     notes.replace('### Installation', '- Extra\n- Extra\n- Extra\n### Installation', 1)]:
            with patch.object(Path, 'read_text', return_value=text), self.assertRaises(ValueError):
                Prerelease.read_notes(path, version)
        features = (ROOT / 'Docs/RELEASE-FEATURES.md').read_text()
        with patch.object(Path, 'read_text', return_value=features.replace('- **DAC**', 'DAC', 1)):
            with self.assertRaisesRegex(ValueError, 'Feature counts differ'):
                Prerelease.read_features()

    def test_prerelease_uses_mac_build_date_and_full_history(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        self.assertNotIn('$ARTIFACT_NAME.txt', workflow)
        self.assertNotIn('artifact }}.txt', workflow)
        self.assertEqual(workflow.count('BUILD_TOOLS: ${{ needs.macos.outputs.build_tools }}'), 2)
        self.assertIn("date -u '+%Y-%m-%d %H:%M UTC'", workflow)
        self.assertIn('build_date: ${{ steps.built.outputs.date }}', workflow)
        job = workflow.split('\n  test-release:\n')[1].split('\n  release:\n')[0]
        self.assertIn('fetch-depth: 0', job)
        self.assertIn('BUILD_DATE: ${{ needs.macos.outputs.build_date }}', job)
        self.assertIn('python3 Tools/Prerelease.py > "$RUNNER_TEMP/test-release-notes.md"', job)
        self.assertIn('--draft --prerelease --latest=false', job)

    def test_stable_draft_matches_beta_layout_without_preview_or_intel(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        job = workflow.split('\n  release:\n')[1]
        self.assertIn('fetch-depth: 0', job)
        self.assertIn('BUILD_DATE: ${{ needs.macos.outputs.build_date }}', job)
        self.assertIn('python3 Tools/Prerelease.py --stable > "$RUNNER_TEMP/release-notes.md"', job)
        self.assertIn('--notes-file "$RUNNER_TEMP/release-notes.md"', job)
        self.assertIn('--verify-tag --draft --title "$VERSION"', job)
        notes = (ROOT / 'Docs/RELEASE-DRAFT.md').read_text()
        version = notes.splitlines()[0].removeprefix('# ')
        current = (ROOT / 'VERSION').read_text().strip()
        if '-beta' not in current:
            self.assertEqual(version, current)
        sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
        name = f'Cinder-{version}-arm64'
        env = dict(os.environ, VERSION=version, RELEASE_TAG=version, GITHUB_SHA=sha,
                   GH_REPO='alienatiz/Cinder', GITHUB_SERVER_URL='https://github.com',
                   GITHUB_RUN_ID='12345678901', BUILD_DATE='2026-01-01 12:34 UTC',
                   BUILD_TOOLS='macOS 27.0.1, Xcode 27.1, Swift 6.4',
                   ARM_ARTIFACT=name, INTEL_ARTIFACT='unavailable')
        body = subprocess.check_output(
            [sys.executable, 'Tools/Prerelease.py', '--stable'], cwd=ROOT, env=env, text=True)
        self.assert_release_layout(body, version, notes, sha)
        self.assertIn(env['BUILD_TOOLS'], body)
        self.assertEqual(body.count('/releases/download/'), 3)
        self.assertIn(f'/releases/download/{version}/SHA256SUMS)', body)
        for ext in ['dmg', 'zip']:
            self.assertIn(f'/releases/download/{version}/{name}.{ext})', body)
        for label in ['CLI preview', 'CLI 미리 보기', 'CLI プレビュー', 'Intel', 'Cinder (Beta)', '-stable']:
            self.assertNotIn(label, body)
        for invalid in [dict(RELEASE_TAG=version + '-stable'), dict(BUILD_DATE='')]:
            with self.assertRaises(ValueError):
                Prerelease.render(dict(env, **invalid), stable=True)

    def test_version_index_is_descending_and_links_to_the_matching_packages(self):
        index = ROOT / 'Docs/RELEASES.md'
        for filename in ['README.md', 'Docs/Locales/README.ko.md', 'Docs/Locales/README.ja.md']:
            page = ROOT / filename
            self.assertIn(f']({os.path.relpath(index, page.parent)})', page.read_text())

        releases = 'https://github.com/alienatiz/Cinder/releases'
        order = []
        for row in index.read_text().splitlines():
            if not row.startswith('| ['):
                continue
            link = re.match(r'\| \[([^]]+)\]\(([^)]+)\)', row)
            self.assertIsNotNone(link, row)
            label, url = link.groups()
            self.assertTrue(url.startswith(f'{releases}/tag/'), row)
            tag = url.split('/')[-1]
            version, _, build = label.partition(' (')
            base, _, channel = version.partition('-')
            stage = 0 if channel == 'dev' else 1 if channel.startswith('beta') else 2
            number = build or channel.removeprefix('beta')
            order.append((tuple(map(int, base.split('.'))), stage, tuple(map(int, re.findall(r'\d+', number)))))
            packages = re.findall(r'\[DMG\]\(([^)]+)\)', row)
            self.assertTrue(packages, row)
            for package in packages:
                self.assertTrue(package.startswith(f'{releases}/download/{tag}/'), row)
        self.assertTrue(order)
        self.assertEqual(order, sorted(set(order), reverse=True))

    def test_draft_rejects_notes_from_another_build(self):
        env = dict(os.environ, VERSION="1.0.0-dev", BUILD_VERSION="0.0.0")
        result = subprocess.run([sys.executable, "Tools/Prerelease.py"], cwd=ROOT,
                                env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Review Docs/PRERELEASE.md", result.stderr)
