import importlib.util
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('source_validation', ROOT / 'Tools/Validate-Source.py')
validator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(validator)


class ReleaseDocumentTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.files = ['ROADMAP.md', 'RELEASE-NOTES.md', 'README.md',
                      'Docs/Locales/README.ko.md', 'Docs/Locales/README.ja.md']
        for path in self.files:
            dest = self.root / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, dest)
        self.identity = dict(PUBLIC_VERSION='9.8.7-beta.2', BUILD_VERSION='99.4.1',
                             RELEASE_CHANNEL='beta', MINIMUM_MACOS='15.0')

    def snapshot(self):
        return {path: (self.root / path).read_text(encoding='utf-8') for path in self.files}

    def test_check_leaves_stale_documents_untouched(self):
        before = self.snapshot()
        with self.assertRaisesRegex(ValueError, '--sync-docs'):
            validator.release_docs(self.root, self.identity)
        self.assertEqual(self.snapshot(), before)

    @patch("builtins.print")
    def test_sync_preserves_history_and_repeated_builds_do_not_rewrite(self, _):
        notes = self.root / 'RELEASE-NOTES.md'
        with notes.open('a', encoding='utf-8') as output:
            output.write('\n# Cinder 0.9.0\nEarlier release\n')
        before = self.snapshot()
        validator.release_docs(self.root, self.identity, sync=True)
        after = self.snapshot()
        for path, text in after.items():
            self.assertIn('9.8.7-beta.2', text)
            self.assertEqual('99.4.1' in text, path == 'ROADMAP.md')
            changed = [a for a, b in zip(before[path].splitlines(), text.splitlines()) if a != b]
            self.assertEqual(len(changed), 1)
        self.assertIn('macOS 15.0+', after['ROADMAP.md'])
        self.assertTrue(after['RELEASE-NOTES.md'].endswith('# Cinder 0.9.0\nEarlier release\n'))
        validator.release_docs(self.root, self.identity)
        with patch.object(Path, 'write_text', side_effect=AssertionError('unexpected write')):
            validator.release_docs(self.root, self.identity, sync=True)
        self.identity['BUILD_VERSION'] = '99.4.2'
        validator.release_docs(self.root, self.identity, sync=True)
        self.assertEqual([k for k, v in self.snapshot().items() if v != after[k]], ['ROADMAP.md'])

    def test_each_language_needs_the_same_number_of_complete_items(self):
        items = {'type': 'Music', 'text': 'Long playlists'}
        changes = {lang: [items] for lang in ('en', 'ko', 'ja')}
        release = {'version': '1.0.0', 'change_count': 1, 'changes': changes}
        validator.validate_summaries(release)
        for lang in changes:
            for bad in ([], [items, items], [dict(items, text=' ')], [dict(items, type='')]):
                with self.assertRaisesRegex(ValueError, lang):
                    validator.validate_summaries(dict(release, changes={**changes, lang: bad}))

    def test_missing_or_ambiguous_label_aborts_before_first_write(self):
        target = self.root / self.files[-1]
        original = target.read_text(encoding='utf-8')
        for text in ['', original + '\n' + original]:
            target.write_text(text, encoding='utf-8')
            before = self.snapshot()
            with self.assertRaisesRegex(ValueError, 'README.ja.md'):
                validator.release_docs(self.root, self.identity, sync=True)
            self.assertEqual(before, self.snapshot())
