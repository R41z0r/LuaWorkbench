"""Regression cases for CI selection and index validation."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import pr_coverage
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


class PullRequestCoverage(unittest.TestCase):
    def setUp(self):
        self.pull = dict(number=18, head=dict(sha='abc'), base=dict(sha='base'))
        self.run = dict(id=10, run_attempt=2, event='pull_request', status='in_progress',
                        head_sha='abc', head_branch='feature/test', head_repository=dict(full_name='owner/repo'),
                        pull_requests=[self.pull])
        self.step = dict(name='Run full validation', status='in_progress', conclusion=None)
        self.job = dict(name='validate', head_sha='abc', status='in_progress',
                        conclusion=None, steps=[self.step])
        sleep = patch.object(pr_coverage.time, 'sleep')
        self.sleep = sleep.start()
        self.addCleanup(sleep.stop)

    def match(self, *responses):
        with patch.object(pr_coverage, 'fetch', side_effect=responses) as api:
            result = pr_coverage.matching_run('owner/repo', 'feature/test', 'abc')
            self.assertEqual(api.call_count, len(responses))
            if result:
                self.assertEqual(api.call_args.args[1], 'actions/runs/10/attempts/2/jobs')
            return result

    def test_wait_for_full_validation(self):
        pulls = [self.pull]
        runs = dict(workflow_runs=[self.run])
        self.assertEqual(self.match(
            pulls, dict(workflow_runs=[]),
            pulls, dict(workflow_runs=[dict(self.run, status='queued')]),
            pulls, runs, dict(jobs=[dict(self.job, steps=[])]),
            pulls, runs, dict(jobs=[self.job])), 10)
        self.assertEqual(self.sleep.call_count, 3)

    def test_completed_validation_and_skipped_steps(self):
        done = dict(status='completed', conclusion='success')
        runs = dict(workflow_runs=[dict(self.run, **done)])
        for outcome in ('success', 'skipped', 'failure', 'cancelled'):
            step = dict(self.step, status='completed', conclusion=outcome)
            job = dict(self.job, steps=[step], **done)
            self.assertEqual(self.match([self.pull], runs, dict(jobs=[job])),
                             10 if outcome == 'success' else None)

    def test_same_commit_is_not_enough(self):
        self.assertIsNone(self.match([]))
        self.assertIsNone(self.match(*[[dict(self.pull, head=dict(sha='old'))]] * 3))
        for change in (dict(head_branch='other'), dict(head_repository=dict(full_name='fork/repo')),
                       dict(head_sha='old'), dict(event='push'), dict(pull_requests=[]),
                       dict(pull_requests=[dict(self.pull, number=19)]),
                       dict(pull_requests=[dict(self.pull, base=dict(sha='old'))])):
            runs = dict(workflow_runs=[dict(self.run, **change)])
            self.assertIsNone(self.match(*([self.pull], runs) * 3))

    def test_missing_cancelled_or_stalled_check_falls_back(self):
        self.assertIsNone(self.match(*([self.pull], dict(workflow_runs=[])) * 3))
        for conclusion in ('failure', 'cancelled', 'skipped'):
            newer = dict(self.run, id=11, status='completed', conclusion=conclusion)
            self.assertIsNone(self.match([self.pull], dict(workflow_runs=[newer, self.run])))
        queued = dict(workflow_runs=[dict(self.run, status='queued')])
        self.assertIsNone(self.match(*([self.pull], queued) * 11))

    def test_wrong_job_or_step_cannot_cover_a_push(self):
        done = dict(status='completed', conclusion='success')
        runs = dict(workflow_runs=[dict(self.run, **done)])
        for change in (dict(head_sha='other'), dict(name='Branch checks'), dict(steps=[]),
                       dict(steps=[dict(self.step, name='Check whitespace and select tests')])):
            job = {**self.job, **done, **change}
            self.assertIsNone(self.match([self.pull], runs, dict(jobs=[job])))

    def test_api_error_cannot_skip_branch_checks(self):
        env = dict(GITHUB_REPOSITORY='owner/repo', GITHUB_REF_NAME='branch', GITHUB_SHA='abc')
        with patch.dict('os.environ', env), patch.object(pr_coverage, 'print'), \
                patch.object(pr_coverage, 'fetch', side_effect=TimeoutError), patch.object(Path, 'open') as output:
            pr_coverage.main()
            output.assert_not_called()


if __name__ == '__main__':
    unittest.main()
