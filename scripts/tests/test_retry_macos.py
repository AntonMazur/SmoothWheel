"""Use GitHub's unassigned job shape without making network requests."""
import unittest
from unittest.mock import patch

import retry_macos as retry


class RetryTests(unittest.TestCase):
    def setUp(self):
        repo = dict(full_name=retry.REPO)
        self.base = dict(ref='develop', sha='a' * 40)
        self.head = dict(ref='fix/task', sha='b' * 40, repo=repo)
        self.pr = dict(state='open', base=self.base.copy(), head=self.head.copy())
        self.run = dict(id=42, run_attempt=1, status='completed', conclusion='failure',
                        event='pull_request', head_sha=self.head['sha'], head_branch=self.head['ref'],
                        path='.github/workflows/ci.yml', repository=repo, head_repository=repo,
                        workflow_id=7, pull_requests=[dict(number=6, head=self.head, base=self.base)])
        self.job = dict(id=8, name='macos', labels=['macos-26'], runner_id=0, runner_name='',
                        status='completed', conclusion='cancelled', steps=[])
        self.notes = [dict(annotation_level='failure', message=retry.UNASSIGNED)]
        self.latest = 42
        self.posts = []
        self.sleeps = []
        mock = patch.object(retry, 'api', self.api)
        mock.start()
        self.addCleanup(mock.stop)

    def api(self, path, *, post=False):
        if post:
            self.assertEqual(path, 'actions/runs/42/rerun-failed-jobs')
            self.posts.append(self.run['run_attempt'])
            self.run['run_attempt'] += 1
            return
        if path == 'actions/runs/42':
            return self.run
        if path == retry.WORKFLOW:
            return dict(id=7)
        if path == f"actions/runs/42/attempts/{self.run['run_attempt']}/jobs":
            return dict(total_count=1, jobs=[dict(self.job, run_attempt=self.run['run_attempt'])])
        if path == 'check-runs/8/annotations':
            return self.notes
        if path == 'pulls/6':
            return self.pr
        if path == 'branches/main':
            return dict(commit=dict(sha=self.run['head_sha']))
        if path.startswith(retry.WORKFLOW + '/runs?'):
            return dict(workflow_runs=[dict(id=self.latest)])
        self.fail(path)

    def test_two_retries_only(self):
        with patch.object(retry.time, 'sleep', self.sleeps.append):
            retry.recover(42, 1)
            retry.recover(42, 2)
            retry.recover(42, 3)
        self.assertEqual(self.sleeps, [120, 30, 300])
        self.assertEqual(self.posts, [1, 2])

    def test_skip_unrelated_runs_and_real_failures(self):
        for target, changes in [
            (self.run, dict(status='queued')), (self.run, dict(conclusion='cancelled')),
            (self.run, dict(conclusion='success')), (self.run, dict(workflow_id=9)),
            (self.run, dict(event='workflow_dispatch')), (self.run, dict(head_repository=dict(full_name='fork'))),
            (self.job, dict(runner_id=18)), (self.job, dict(steps=[dict(conclusion='failure')])),
            (self.job, dict(labels=['ubuntu-latest'])), (self.notes[0], dict(message='Timed out')),
            (self.pr, dict(state='closed')), (self.pr['head'], dict(sha='updated')),
            (self.pr['base'], dict(sha='changed'))]:
            with self.subTest(changes=changes), patch.dict(target, changes):
                self.assertFalse(retry.eligible(42, 1))
        self.assertFalse(retry.eligible(42, 2))
        self.latest = 43
        self.assertFalse(retry.eligible(42, 1))

    def test_change_during_pause(self):
        with patch.object(retry.time, 'sleep', lambda _: self.pr.update(state='closed')):
            retry.recover(42, 1)
        self.assertEqual(self.posts, [])

    def test_no_retry_of_successful_second_attempt(self):
        def wait(seconds):
            if seconds == 30:
                self.run['conclusion'] = 'success'
        with patch.object(retry.time, 'sleep', wait):
            retry.recover(42, 1)
        self.assertEqual(self.posts, [1])

    def test_protected_push(self):
        self.run.update(event='push', head_branch='main', pull_requests=[])
        self.assertTrue(retry.eligible(42, 1))
        self.run.update(head_branch='other')
        self.assertFalse(retry.eligible(42, 1))
