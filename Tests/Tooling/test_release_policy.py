from pathlib import Path
import hashlib
import importlib.util
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('release_policy', ROOT / 'Tools/Check-Release.py')
policy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(policy)
SHA = 'a' * 40


class ReleasePolicyTests(unittest.TestCase):
    def write_download(self, path):
        path.write_bytes(path.name.encode())
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        path.with_name(path.name + '.sha256').write_text(f'{digest}  {path.name}\n')

    def assert_release_files(self, output, names):
        self.assertEqual({path.name for path in output.iterdir()}, names | {'SHA256SUMS'})
        expected = ''.join(f'{hashlib.sha256((output / name).read_bytes()).hexdigest()}  {name}\n'
                           for name in sorted(names))
        self.assertEqual((output / 'SHA256SUMS').read_text(), expected)

    def test_beta1_shares_downloads_with_beta0(self):
        env = dict(VERSION='1.1.0-beta1', GITHUB_SHA=SHA, ARM_ARTIFACT='Cinder-1.1.0-beta1-arm64',
                   INTEL_ARTIFACT='Cinder-1.1.0-beta1-x86_64')
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            output = directory / 'public'
            pairs = []
            for key, suffix in [('ARM_ARTIFACT', 'arm64'), ('INTEL_ARTIFACT', 'x86_64-experimental')]:
                for ext in ('.dmg', '.zip'):
                    path = directory / (env[key] + ext)
                    self.write_download(path)
                    pairs.append((path, output / f'Cinder-staging-1.1.0-beta1-aaaaaaa-{suffix}{ext}'))
            with self.assertRaisesRegex(ValueError, 'Expected'):
                policy.prepare_downloads(directory, output, dict(env, ARM_ARTIFACT=env['INTEL_ARTIFACT']))
            policy.prepare_downloads(directory, output, env)
            self.assert_release_files(output, {file.name for pair in pairs for file in pair})
            for primary, legacy in pairs:
                self.assertEqual(primary.read_bytes(), legacy.read_bytes())

    def test_after_beta1_only_primary_downloads_are_attached(self):
        for version in ('1.1.0-beta2', '1.1.0', '1.1.1', '1.2.0', '2.0.0-beta1'):
            with self.subTest(version=version), tempfile.TemporaryDirectory() as tmp:
                directory = Path(tmp)
                env = dict(VERSION=version, GITHUB_SHA=SHA, ARM_ARTIFACT=f'Cinder-{version}-arm64')
                if '-beta' in version:
                    env['INTEL_ARTIFACT'] = f'Cinder-{version}-x86_64'
                for name in filter(None, [env['ARM_ARTIFACT'], env.get('INTEL_ARTIFACT')]):
                    for ext in ('.dmg', '.zip'):
                        self.write_download(directory / (name + ext))
                expected = {path.name for path in directory.iterdir() if path.suffix in ('.dmg', '.zip')}
                (directory / 'notes.txt').write_text('private build information')
                (directory / 'unrelated.zip').write_bytes(b'not a release asset')
                output = directory / 'public'
                policy.prepare_downloads(directory, output, env)
                self.assert_release_files(output, expected)

    def test_invalid_download_is_not_shared(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            path = directory / 'Cinder-1.1.0-arm64.dmg'
            path.write_bytes(b'changed')
            path.with_suffix('.dmg.sha256').write_text(f'{"0" * 64}  {path.name}\n')
            with self.assertRaisesRegex(ValueError, 'Checksum'):
                policy.prepare_downloads(directory, directory / 'public',
                                         dict(VERSION='1.1.0', GITHUB_SHA=SHA, ARM_ARTIFACT=path.stem))
            self.assertFalse((directory / 'public').exists())

    def plan(self, version='1.1.0-beta', ref='refs/heads/dev', event='push', base='', on_main=False, **options):
        return policy.build_plan(version, ref, event, base, SHA, on_main, **options)

    def test_shell_and_release_identity_match(self):
        version = (ROOT / 'VERSION').read_text().strip()
        channel, build = policy.parse_version(version)
        shell = subprocess.check_output(
            ['bash', '-ec', 'source ./Build-Identity.sh && echo "$PUBLIC_VERSION $RELEASE_CHANNEL $BUILD_VERSION"'],
            cwd=ROOT, text=True)
        self.assertEqual(shell.strip(), f'{version} {channel} {build}')

    def test_development_builds_are_not_releases(self):
        result = self.plan()
        self.assertEqual(result['channel'], 'dev')
        self.assertEqual(result['artifact'], 'Cinder-dev-1.1.0-beta-aaaaaaa-arm64')
        self.assertEqual(self.plan(event='workflow_dispatch')['channel'], 'staging')
        for version in ['1.1.0-beta', '1.1.0-beta0', '1.1.0-beta2']:
            with self.subTest(version=version):
                self.assertEqual(self.plan(version=version, ref='refs/heads/beta')['channel'], 'beta')
        with self.assertRaises(ValueError):
            self.plan(version='1.0.0')

    def test_main_requires_stable_version_but_is_not_automatically_published(self):
        self.assertEqual(self.plan(version='1.0.0', ref='refs/heads/main')['channel'], 'candidate')
        with self.assertRaises(ValueError):
            self.plan(ref='refs/heads/main')

    def test_test_release_is_opt_in_and_identifies_version_branch_and_commit(self):
        self.assertNotIn('test_tag', self.plan(event='workflow_dispatch'))
        options = dict(ref='refs/heads/beta', event='workflow_dispatch', test_release=True)
        result = self.plan(**options)
        self.assertEqual(result['channel'], 'staging')
        self.assertEqual(result['version'], '1.1.0-beta')
        self.assertEqual(result['test_tag'], 'test-1.1.0-beta-aaaaaaa')
        self.assertEqual(result['test_tag'], self.plan(**options)['test_tag'])
        other_commit = policy.build_plan('1.1.0-beta', 'refs/heads/beta', 'workflow_dispatch', '', 'b' * 40,
                                         test_release=True)
        self.assertNotEqual(result['test_tag'], other_commit['test_tag'])

    def test_beta_order_and_stable_promotion(self):
        versions = ['1.1.0-beta', '1.1.0-beta0', '1.1.0-beta1', '1.1.0-beta2', '1.1.0-beta10',
                    '1.1.0', '1.1.1-beta', '1.2.0-beta']
        self.assertEqual([policy.parse_version(v)[1] for v in versions],
                         ['101.0.0', '101.0.1', '101.0.2', '101.0.3', '101.0.11', '101.0.99', '101.1.0', '102.0.0'])

    def test_only_beta_branch_can_make_beta_drafts(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        draft = workflow.split('  test-release:', 1)[1].split('  release:', 1)[0]
        self.assertIn("github.ref == 'refs/heads/beta'", draft)
        self.assertIn("needs.source.outputs.test_tag != ''", draft)
        self.assertIn('--target "$GITHUB_SHA"', draft)
        self.assertIn('branches: [dev, beta, main]', workflow)
        self.assertEqual(self.plan(ref='refs/pull/12/merge', event='pull_request', base='beta')['channel'], 'review')
        with self.assertRaises(ValueError):
            self.plan('1.1.0', ref='refs/heads/beta')

    def test_test_tag_uses_exact_public_version(self):
        for version in ['1.1.0-beta', '1.1.0-beta0', '1.1.0-beta1', '1.1.0-beta2',
                        '2.0.0-beta', '3.0.0-beta1', '10.0.0-beta2']:
            with self.subTest(version=version):
                result = self.plan(version=version, ref='refs/heads/beta', event='workflow_dispatch', test_release=True)
                expected = f'test-{version}-aaaaaaa' if version in ('1.1.0-beta', '1.1.0-beta0') else version
                self.assertEqual(result['test_tag'], expected)
                self.assertEqual(result['version'], version)

    def test_minor_and_patch_betas_can_stage_but_cannot_create_drafts(self):
        for version in ('1.1.1-beta', '1.2.0-beta0', '2.0.1-beta1', '2.1.0-beta', '3.1.2-beta3'):
            with self.subTest(version=version):
                self.assertEqual(self.plan(version)['channel'], 'dev')
                self.assertNotIn('test_tag', self.plan(version, event='workflow_dispatch'))
                options = dict(ref='refs/heads/beta', event='workflow_dispatch', intel_experimental=True)
                internal = self.plan(version, **options)
                self.assertIn('intel_artifact', internal)
                self.assertNotIn('test_tag', internal)
                with self.assertRaisesRegex(ValueError, 'public beta'):
                    self.plan(version, **options, test_release=True)

    def test_minor_and_patch_releases_go_directly_to_stable(self):
        for version in ('1.1.1', '1.2.0', '2.0.1', '2.1.0'):
            with self.subTest(version=version):
                self.assertEqual(self.plan(version, 'refs/heads/main')['channel'], 'candidate')
                release = self.plan(version, f'refs/tags/{version}', on_main=True)
                self.assertEqual(release['channel'], 'release')
                self.assertNotIn('test_tag', release)
                self.assertNotIn('intel_artifact', release)

    def test_test_release_rejects_automatic_runs_and_other_refs(self):
        for options in [
            dict(event='push', ref='refs/heads/beta'),
            dict(event='local'),
            dict(event='workflow_dispatch', ref='refs/heads/dev'),
            dict(event='pull_request', ref='refs/pull/12/merge', base='dev'),
            dict(event='workflow_dispatch', ref='refs/heads/main', version='1.0.0'),
            dict(event='workflow_dispatch', ref='refs/tags/1.0.0', version='1.0.0', on_main=True),
            dict(event='workflow_dispatch', ref='refs/heads/test-build'),
        ]:
            with self.subTest(options=options):
                with self.assertRaises(ValueError):
                    self.plan(**options, test_release=True)

    def test_test_tag_does_not_change_between_workflow_runs(self):
        for run_id, attempt in [('123', '1'), ('123', '2'), ('124', '1')]:
            with self.subTest(run_id=run_id, attempt=attempt):
                with patch.dict(policy.os.environ, GITHUB_RUN_ID=run_id, GITHUB_RUN_ATTEMPT=attempt):
                    result = self.plan(ref='refs/heads/beta', event='workflow_dispatch', test_release=True)
                    self.assertEqual(result['test_tag'], 'test-1.1.0-beta-aaaaaaa')

    def test_intel_is_optional_and_keeps_arm64_artifacts_and_test_tags(self):
        self.assertNotIn('intel_artifact', self.plan(event='workflow_dispatch'))
        for test_release in [False, True]:
            with self.subTest(test_release=test_release):
                options = dict(ref='refs/heads/beta', event='workflow_dispatch', test_release=test_release)
                standard = self.plan(**options)
                intel = self.plan(**options, intel_experimental=True)
                self.assertEqual(intel.pop('intel_artifact'),
                                 'Cinder-staging-1.1.0-beta-aaaaaaa-x86_64-experimental')
                self.assertEqual(intel, standard)

    def test_intel_version_check_requires_the_private_launcher_before_archiving(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        intel = workflow.split('run: bash Build-DMG.command intel-experimental', 1)[1]
        check, archive = intel.split('      - name: Archive Intel Beta app', 1)
        self.assertIn("if: needs.source.outputs.intel_artifact != ''", check)
        self.assertIn('cd dist/intel-experimental', archive)
        script = check.split('run: |', 1)[1]
        with tempfile.TemporaryDirectory(prefix='Intel check ') as directory:
            work = Path(directory)
            (work / 'VERSION').write_text('1.1.0-beta1\n')
            (work / 'Tools').mkdir()
            (work / 'Tools/rosetta_test.py').write_text(
                'from pathlib import Path\nprint(Path("private launcher").resolve())\n')
            launcher = work / 'private launcher'
            for version, code, success in [('1.1.0-beta1', 0, True), ('1.1.0-beta0', 0, False),
                                           ('1.1.0-beta1', 1, False)]:
                launcher.write_text(f'#!/bin/sh\ntest "$1" = --version || exit 2\necho {version}\nexit {code}\n')
                launcher.chmod(0o700)
                result = subprocess.run(['bash', '-ec', script], cwd=work, capture_output=True)
                self.assertEqual(result.returncode == 0, success, result.stderr)

    def test_intel_rejects_automatic_runs_and_non_beta_refs(self):
        for options in [
            dict(event='push', ref='refs/heads/beta'),
            dict(event='local'),
            dict(event='workflow_dispatch', ref='refs/heads/dev'),
            dict(event='pull_request', ref='refs/pull/12/merge', base='dev'),
            dict(event='workflow_dispatch', ref='refs/heads/main', version='1.0.0'),
            dict(event='workflow_dispatch', ref='refs/tags/1.0.0', version='1.0.0', on_main=True),
        ]:
            with self.subTest(options=options):
                with self.assertRaises(ValueError):
                    self.plan(**options, intel_experimental=True)

    def test_release_requires_matching_stable_tag_and_main_ancestry(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        self.assertIn("tags: ['[0-9]+.[0-9]+.[0-9]+']", workflow)
        self.assertIn("startsWith(github.ref, 'refs/tags/') && needs.source.outputs.channel == 'release'", workflow)
        result = self.plan(version='1.0.0', ref='refs/tags/1.0.0', on_main=True)
        self.assertEqual(result['channel'], 'release')
        self.assertEqual(result['artifact'], 'Cinder-1.0.0-arm64')
        self.assertEqual(policy.release_tag('1.10.12', SHA), '1.10.12')
        self.assertEqual(self.plan(version='1.10.12', ref='refs/tags/1.10.12', on_main=True)['channel'], 'release')
        for version, ref, on_main in [
            ('1.0.0', 'refs/tags/1.0.1', True),
            ('1.0.0', 'refs/tags/1.0.0', False),
            ('1.1.0-beta', 'refs/tags/v1.1.0-beta', True),
            ('1.0.0-beta.1', 'refs/tags/v1.0.0-beta.1', True),
            ('1.0.0', 'refs/tags/latest', True),
            ('1.0.0', 'refs/tags/v1.0.0', True),
            ('1.0.0', 'refs/tags/1.0.0-stable', True),
            ('1.0.0', 'refs/tags/1.0.0-beta1', True),
            ('1.0.0-beta', 'refs/tags/1.0.0-beta', True),
        ]:
            with self.subTest(version=version, ref=ref, on_main=on_main):
                with self.assertRaises(ValueError):
                    self.plan(version, ref, on_main=on_main)

    def test_pull_requests_check_target_channel_and_produce_review_artifacts(self):
        self.assertEqual(self.plan(ref='refs/pull/12/merge', event='pull_request', base='dev')['channel'], 'review')
        self.assertEqual(self.plan(version='1.0.0', ref='refs/pull/12/merge', event='pull_request', base='main')['channel'], 'review')
        with self.assertRaises(ValueError):
            self.plan(ref='refs/pull/12/merge', event='pull_request', base='main')
        with self.assertRaises(ValueError):
            self.plan(event='pull_request', base='dev')

    def test_three_follow_up_betas_then_require_a_critical_fix(self):
        for version in ['1.1.0-beta', '1.1.0-beta0', '1.1.0-beta1', '1.1.0-beta2', '2.0.0-beta']:
            policy.check_beta_cycle(version, '')
        for version in ['1.1.0-beta3', '1.1.0-beta10', '2.0.0-beta3']:
            with self.assertRaisesRegex(ValueError, 'critical bug'):
                policy.check_beta_cycle(version, '  ')
            policy.check_beta_cycle(version, 'Fix a crash on launch')

    def test_only_a_published_stable_release_closes_its_beta_series(self):
        stable = dict(tag_name='1.1.0', draft=False, prerelease=False, published_at='2027-01-01T00:00:00Z')
        pending = [dict(stable, draft=True), dict(stable, published_at=None), dict(stable, prerelease=True)]
        for version in ('1.1.0-beta', '1.1.0-beta0', '1.1.0-beta1', '1.1.0-beta2', '1.1.0-beta3'):
            tag = policy.release_tag(version, SHA)
            with self.subTest(version=version):
                policy.check_beta_draft(version, tag, pending)
                with self.assertRaisesRegex(ValueError, 'already shipped'):
                    policy.check_beta_draft(version, tag, [*pending, stable])
        policy.check_beta_draft('2.0.0-beta', '2.0.0-beta', [stable])
        with self.assertRaisesRegex(ValueError, 'already shipped'):
            policy.check_beta_draft('2.0.0-beta1', '2.0.0-beta1', [stable, dict(stable, tag_name='2.0.0')])

    def test_draft_job_rechecks_releases_after_packaging(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text()
        draft = workflow.split('  test-release:', 1)[1].split('  release:', 1)[0]
        self.assertLess(draft.index('--prepare-downloads'), draft.index('--check-beta-draft'))
        self.assertLess(draft.index('--check-beta-draft'), draft.index('gh release create'))
        with self.assertRaisesRegex(ValueError, 'public beta'):
            policy.check_beta_draft('1.2.0-beta', '1.2.0-beta', [])
        with self.assertRaisesRegex(ValueError, 'next public version'):
            policy.check_beta_draft('1.1.0-beta1', '1.1.0-beta1',
                                    [dict(tag_name='test-1.1.0-beta1-aaaaaaa', draft=True)])

    def test_preflight_finds_a_stable_release_on_later_pages(self):
        pages = '[[{"tag_name":"1.1.0-beta1","draft":true}], ' \
                '[{"tag_name":"1.1.0","draft":false,"prerelease":false,"published_at":"2027-01-01"}]]'
        with patch.object(policy.subprocess, 'check_output', return_value=pages) as query:
            releases = policy.github_releases()
        self.assertIn('--paginate', query.call_args.args[0])
        self.assertIn('--slurp', query.call_args.args[0])
        with self.assertRaisesRegex(ValueError, 'already shipped'):
            policy.check_beta_draft('1.1.0-beta2', '1.1.0-beta2', releases)

    def test_one_distribution_per_beta_version_allows_reruns(self):
        tag = 'test-1.1.0-beta-aaaaaaa'
        policy.check_existing('1.1.0-beta', tag, [tag, 'test-1.1.0-beta0-bbbbbbb', 'v1.1.0'])
        with self.assertRaisesRegex(ValueError, 'next public version'):
            policy.check_existing('1.1.0-beta', tag, [tag, 'test-1.1.0-beta-bbbbbbb'])

        policy.check_existing('1.1.0-beta1', '1.1.0-beta1', ['1.1.0-beta1', '1.1.0-beta10'])
        with self.assertRaises(ValueError):
            policy.check_existing('1.1.0-beta1', '1.1.0-beta1', ['test-1.1.0-beta1-aaaaaaa'])
        with self.assertRaises(ValueError):
            policy.check_existing('1.1.0-beta0', 'test-1.1.0-beta0-aaaaaaa', ['1.1.0-beta0'])

    def test_bridge_and_first_short_tag_include_both_update_packages(self):
        for version in ('1.1.0-beta0', '1.1.0-beta1'):
            with self.subTest(version=version):
                args = dict(version=version, ref='refs/heads/beta', event='workflow_dispatch')
                self.assertNotIn('intel_artifact', self.plan(**args))
                draft = self.plan(**args, test_release=True)
                if version == '1.1.0-beta0':
                    self.assertEqual(draft['artifact'], f'Cinder-staging-{version}-aaaaaaa-arm64')
                    self.assertEqual(draft['intel_artifact'], f'Cinder-staging-{version}-aaaaaaa-x86_64-experimental')
                else:
                    self.assertEqual(draft['artifact'], 'Cinder-1.1.0-beta1-arm64')
                    self.assertEqual(draft['intel_artifact'], 'Cinder-1.1.0-beta1-x86_64')
                self.assertEqual(draft, self.plan(**args, test_release=True, intel_experimental=True))
        stable = self.plan(version='1.1.0', ref='refs/tags/1.1.0', on_main=True)
        self.assertNotIn('intel_artifact', stable)

    def test_new_beta_download_names_do_not_depend_on_the_commit(self):
        for version in ('1.1.0-beta2', '2.0.0-beta'):
            for sha in (SHA, 'b' * 40):
                plan = policy.build_plan(version, 'refs/heads/beta', 'workflow_dispatch', '', sha,
                                         test_release=True, intel_experimental=True)
                self.assertEqual(plan['artifact'], f'Cinder-{version}-arm64')
                self.assertEqual(plan['intel_artifact'], f'Cinder-{version}-x86_64')

    def test_short_tags_wait_for_published_compatibility_packages(self):
        tag = 'test-1.1.0-beta0-aaaaaaa'
        assets = [dict(name=f'Cinder-staging-1.1.0-beta0-aaaaaaa-{arch}.{ext}', size=32, state='uploaded')
                  for arch in ('arm64', 'x86_64-experimental') for ext in ('zip', 'xml', 'dmg')]
        bridge = dict(tag_name=tag, target_commitish=SHA, prerelease=True, draft=False,
                      published_at='2026-12-28T10:00:00Z', assets=assets)
        policy.check_bridge([bridge], {tag: SHA})
        for refs in [{}, {tag: 'b' * 40}]:
            with self.assertRaises(ValueError):
                policy.check_bridge([bridge], refs)
        for override in [dict(draft=True), dict(prerelease=False), dict(published_at=None),
                         dict(tag_name='1.1.0-beta0'), dict(target_commitish='beta'),
                         dict(assets=assets[:-1]), dict(assets=assets[2:]),
                         dict(assets=assets[:-1] + [dict(assets[-1], size=0)])]:
            with self.subTest(override=override), self.assertRaises(ValueError):
                policy.check_bridge([dict(bridge, **override)], {tag: SHA})

    def test_unsupported_refs_and_malformed_versions_fail_closed(self):
        for ref in ['refs/heads/latest', 'refs/heads/release/1.0', 'refs/heads/dev\nchannel=release']:
            with self.assertRaises(ValueError):
                self.plan(ref=ref)
        for version in ['1.0', '01.0.0', '1.0.0-dev', '1.1.0-beta01', '1.1.0-beta98', '1.1.0-beta.', '1.1.0-beta.01', '1.1.0-beta.1.2', '1.0.0\n', '1.0.0+build.2']:
            with self.assertRaises(ValueError):
                self.plan(version=version)
        with self.assertRaises(ValueError):
            self.plan(event='pull_request_target')

    def test_anchors_distribution_to_the_exact_version_commit(self):
        for version, ref, event in [('1.1.0-beta', 'refs/heads/beta', 'workflow_dispatch'),
                                    ('1.1.0-beta0', 'refs/heads/beta', 'workflow_dispatch'),
                                    ('1.1.0', 'refs/tags/1.1.0', 'push')]:
            policy.check_release_commit(version, ref, event, f'Prepare {version}')
            for subject in ['Fix playback', 'Prepare 1.0.0-dev', f'Prepare {version} preview']:
                with self.assertRaisesRegex(ValueError, 'reviewed release commit'):
                    policy.check_release_commit(version, ref, event, subject)
        policy.check_release_commit('1.1.0-beta', 'refs/heads/dev', 'workflow_dispatch', 'Fix playback')
        policy.check_release_commit('1.1.0-beta', 'refs/heads/beta', 'push', 'Fix playback')

    def test_revision_subject_is_specific_to_the_exact_beta_version(self):
        version = '1.1.0-beta1'
        ref = 'refs/heads/beta'
        policy.check_release_commit(version, ref, 'workflow_dispatch', f'Prepare {version} revision')
        draft = policy.build_plan(version, ref, 'workflow_dispatch', '', SHA, test_release=True)
        self.assertEqual(draft['test_tag'], version)
        self.assertEqual(draft['version'], version)
        self.assertEqual(draft['artifact'], f'Cinder-{version}-arm64')
        self.assertEqual(draft['intel_artifact'], f'Cinder-{version}-x86_64')
        for subject in ['Prepare 1.1.0-beta0 revision', f'Prepare {version} revision 2']:
            with self.assertRaisesRegex(ValueError, 'reviewed release commit'):
                policy.check_release_commit(version, ref, 'workflow_dispatch', subject)
        with self.assertRaisesRegex(ValueError, 'reviewed release commit'):
            policy.check_release_commit('1.1.0', 'refs/tags/1.1.0', 'push', 'Prepare 1.1.0 revision')

    def test_local_working_records_cannot_enter_tracked_tree(self):
        policy.check_tracked_files(['README.md', 'Sources/CinderApp/AppModel.swift'])
        for path in ['AGENTS.md', 'Sources/AGENTS.md', 'CHATGPT-HANDOFF.md',
                     'NATIVE-VALIDATION.json', 'DEVELOPMENT-TREE-VALIDATION.json',
                     'Docs/History/MIGRATION.md', 'Docs/Audio/DEVICE-VALIDATION.md',
                     'Docs/Audio/PRESET-MUSIC-VALIDATION.json']:
            with self.assertRaises(ValueError):
                policy.check_tracked_files(['README.md', path])


if __name__ == '__main__':
    unittest.main()
