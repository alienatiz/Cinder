from pathlib import Path
import os
import re
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PrereleaseTests(unittest.TestCase):
    def test_release_titles_use_only_the_public_version(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        for name in ('test-release', 'release'):
            job = workflow.split(f'\n  {name}:\n', 1)[1].split('\n  release:\n', 1)[0]
            self.assertIn('VERSION: ${{ needs.source.outputs.version }}', job)
            self.assertNotIn('BUILD_VERSION', job)
            self.assertEqual(re.findall(r'--title "([^"]*)"', job), ['$VERSION'])

    def test_draft_uses_public_version_and_only_available_packages(self):
        notes = (ROOT / 'Docs/PRERELEASE.md').read_text()
        current = (ROOT / 'VERSION').read_text().strip()
        version = notes.splitlines()[0].removeprefix('# ')
        if '-beta' in current:
            self.assertEqual(version, current)
        sha = 'a' * 40
        tag = f'test-{version}-{sha[:7]}' if version in ('1.1.0-beta', '1.1.0-beta0') else version
        prefix = f'Cinder-staging-{version}-{sha[:7]}'
        for intel in ('', prefix + '-x86_64-experimental'):
            with self.subTest(intel=bool(intel)):
                env = dict(os.environ, VERSION=version, GITHUB_SHA=sha, GH_REPO='alienatiz/Cinder',
                           GITHUB_SERVER_URL='https://github.com', GITHUB_RUN_ID='123',
                           TEST_TAG=tag, ARM_ARTIFACT=prefix + '-arm64', INTEL_ARTIFACT=intel)
                body = subprocess.check_output(
                    [sys.executable, 'Tools/Prerelease.py'], cwd=ROOT, env=env, text=True)
                self.assertIn(f'**Cinder {version}**', body)
                self.assertNotRegex(body, r'(?i)(?:build|빌드|ビルド)\s*\d+')
                self.assertIn('Cinder (Beta)', body)
                self.assertEqual('Intel' in body, bool(intel))
                for label in ('Intel Beta (x86_64)', 'Intel 베타', 'Intel ベータ版',
                              'Legacy', '레거시', 'レガシー'):
                    self.assertEqual(label in body, bool(intel), label)
                self.assertEqual(body.count('macOS 28'), 3 if intel else 0)
                self.assertNotIn('experimental', re.sub(r'https://[^ )]+', '', body))
                self.assertEqual(body.count('/releases/download/'), 4 if intel else 2)
                for name in filter(None, [env['ARM_ARTIFACT'], intel]):
                    for suffix in ['zip', 'dmg']:
                        self.assertIn(f'/releases/download/{tag}/{name}.{suffix})', body)
                for section in notes.split('\n## ')[1:]:
                    for line in section.splitlines()[1:]:
                        if line.strip():
                            self.assertIn(line, body)
                self.assertNotIn(' · ', body)
                self.assertEqual(re.findall(r'^## (.+)$', body, re.M),
                                 ['Downloads', 'Changelog', 'Installation and testing'])
                self.assertLess(body.index(notes.split('## en\n\n')[1].splitlines()[0]), body.index('## Downloads'))
                previous = re.search(r'^Previous commit (\w+)$', notes, re.M)
                if previous:
                    self.assertIn('/compare/' + previous[1] + '...' + sha, body)
                self.assertIn('/actions/runs/123', body)
                self.assertIn('/commit/' + sha, body)
                self.assertIn(f'/blob/{sha}/RELEASE-NOTES.md', body)
                index = '[All versions](https://github.com/alienatiz/Cinder/blob/dev/Docs/RELEASES.md)'
                self.assertEqual(body.count(index), 1)
                self.assertNotIn('/blob/dev/', body.replace(index, ''))
                self.assertEqual(body.count('<details>'), 2)
                self.assertEqual(body.count('</details>'), 2)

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
