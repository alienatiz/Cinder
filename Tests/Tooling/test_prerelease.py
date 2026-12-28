from pathlib import Path
import json
import os
import re
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PrereleaseTests(unittest.TestCase):
    def test_release_titles_use_only_the_version_and_bundle_build(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        for name in ('test-release', 'release'):
            job = workflow.split(f'\n  {name}:\n', 1)[1].split('\n  release:\n', 1)[0]
            self.assertIn('VERSION: ${{ needs.source.outputs.version }}', job)
            self.assertIn('BUILD_VERSION: ${{ needs.source.outputs.build }}', job)
            self.assertEqual(re.findall(r'--title "([^"]*)"', job), ['$VERSION ($BUILD_VERSION)'])

    def test_draft_uses_public_version_and_only_available_packages(self):
        version = (ROOT / 'VERSION').read_text().strip()
        identity = (ROOT / 'Build-Identity.sh').read_text()
        internal = re.search(r'^BUILD_VERSION="([^"]+)"', identity, re.M).group(1)
        history = json.loads((ROOT / 'Sources/CinderApp/Resources/changelog.json').read_text())
        release = history['releases'][0]
        sha = 'a' * 40
        tag = 'test-' + version.split('-')[0] + '-dev-' + internal + '-' + sha[:7]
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
                if internal != version.split('-')[0]:
                    self.assertNotIn(internal, re.sub(r'https://[^ )]+', '', body))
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
                for lang in ('en', 'ko', 'ja'):
                    entries = release['changes'][lang]
                    self.assertEqual(len(entries), release['change_count'])
                    for entry in entries:
                        self.assertIn(entry['text'], body)
                self.assertIn('/actions/runs/123', body)
                self.assertIn('/commit/' + sha, body)
                self.assertEqual(body.count('<details>'), 2)
                self.assertEqual(body.count('</details>'), 2)
