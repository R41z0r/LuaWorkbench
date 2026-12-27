"""Regression cases for CI selection and index validation."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

from check_changes import docs_only, scope


class CheckChanges(unittest.TestCase):
    def test_docs(self):
        self.assertTrue(docs_only(['README.md', 'CONTRIBUTING.md', 'docs/sub/guide.md']))
        for path in ('CHANGELOG.md', 'THIRD_PARTY.md', '.github/workflows/ci.yml',
                     'docs/test.lua', 'UI.lua', '!!!LuaWorkbench.toc', 'scripts/deploy.py'):
            self.assertFalse(docs_only(['README.md', path]), path)
        self.assertFalse(docs_only([]))

    def test_index_and_base(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)

            def git(*args):
                return subprocess.check_output(['git', *args], cwd=root).strip().decode()

            git('init', '-q')
            (root / 'UI.lua').write_text('return 1\n')
            git('add', 'UI.lua')
            def commit():
                git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
                    '-c', 'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture')

            commit()
            base = git('rev-parse', 'HEAD')
            previous = os.getcwd()
            try:
                os.chdir(tmp)
                (root / 'README.md').write_text('Hello\n')
                git('add', 'README.md')
                self.assertFalse(scope(staged=True))
                commit()
                self.assertFalse(scope(base))
                git('mv', 'UI.lua', 'CONTRIBUTING.md')
                self.assertTrue(scope(staged=True))
                commit()
                self.assertTrue(scope('0' * 40))
                self.assertTrue(scope(base))
            finally:
                os.chdir(previous)


if __name__ == '__main__':
    unittest.main()
