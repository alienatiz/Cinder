from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'Tools'))
import release_history

BASE, MID, HEAD = (c * 40 for c in 'abc')


class ReleaseHistoryTests(unittest.TestCase):
    def test_ranges_partition_the_previous_release_to_the_reviewed_commit(self):
        header = f'Previous commit {BASE}\n- {MID} Output\n- HEAD Settings'
        with patch.object(release_history, 'git', side_effect=['1.1.0-beta', BASE, '3', MID, '1']) as git:
            title, links = release_history.commit_links('repo', HEAD, header)
        self.assertEqual(title, '4 commits since 1.1.0-beta')
        self.assertIn(f'[Output](repo/compare/{BASE}...{MID}) (3)', links)
        self.assertIn(f'[Settings](repo/commit/{HEAD}) (1)', links)
        self.assertIn(f'[Compare all changes](repo/compare/{BASE}...{HEAD})', links)
        git.assert_any_call('rev-list', '--count', f'{MID}..{HEAD}')

    def test_reject_unordered_incomplete_or_unrelated_groups(self):
        for groups in ['', f'- {MID} Incomplete', f'- {BASE} Empty\n- HEAD More',
                       '- HEAD First\n- HEAD Again', '- invalid Missing\n- HEAD Last',
                       f'- {MID} Unrelated\n- HEAD Last']:
            with self.subTest(groups=groups), patch.object(release_history, 'git', return_value=HEAD):
                with self.assertRaises(ValueError):
                    release_history.commit_links('repo', HEAD, f'Previous commit {BASE}\n{groups}')
