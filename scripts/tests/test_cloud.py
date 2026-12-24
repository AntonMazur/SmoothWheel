"""Cloud gates work without live credentials. The real PR supplies the integration test."""
import unittest
from unittest.mock import patch

import cloud_checks as checks
import cloud


class CloudTests(unittest.TestCase):
    def setUp(self):
        self.head, self.base = 'a'*40, 'b'*40
        self.branch = 'ci/example'
        repo = dict(id=checks.REPO_ID)
        self.pr = dict(number=8, state='open', mergeable=True, merge_commit_sha='c'*40,
                       head=dict(repo=repo, ref=self.branch, sha=self.head),
                       base=dict(repo=repo, ref='develop', sha=self.base))
        self.run = dict(id=11, run_attempt=1, repository=repo, head_repository=repo,
                        path=checks.WORKFLOW, head_sha=self.head, head_branch=self.branch,
                        event='pull_request', pull_requests=[self.pr], status='completed',
                        conclusion='success', html_url='fixture')

    def test_pr_scope(self):
        args = (8, self.branch, self.head, self.base)
        checks.validate_pr(self.pr, *args)
        for change in [dict(number=9), dict(mergeable=None), dict(auto_merge={'enabled': True}),
                       dict(base=dict(self.pr['base'], ref='main')),
                       dict(head=dict(self.pr['head'], repo=dict(id=1)))]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                checks.validate_pr({**self.pr, **change}, *args)
        for name in ['main', 'develop', 'work/x', 'ci/../x', 'feature/', 'ci/A']:
            with self.assertRaises(ValueError):
                checks.task(name)

    def test_run_identity_and_status(self):
        checks.validate_run(self.pr, self.run)
        for change in [dict(status='queued'), dict(conclusion='failure'), dict(conclusion='cancelled'),
                       dict(event='push'), dict(path='other'), dict(head_sha='old'),
                       dict(pull_requests=[]), dict(pull_requests=[dict(self.pr, number=9)]),
                       dict(pull_requests=[dict(self.pr, base=dict(sha='other'))])]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                checks.validate_run(self.pr, {**self.run, **change})

    def test_new_unbound_run_blocks_previous_success(self):
        newer = dict(self.run, id=12, pull_requests=[], status='queued', conclusion=None)
        with patch.object(checks.dev, 'git', side_effect=[self.head, self.branch]), \
                patch.object(checks, 'api', side_effect=[
                    self.pr, dict(commit=dict(sha=self.base)), dict(workflow_runs=[newer, self.run])]):
            with self.assertRaises(ValueError):
                checks.current(8)

    def test_multiple_push_urls_rejected(self):
        url = 'https://github.com/' + checks.REPO
        with patch.object(cloud, 'git', side_effect=[url, url + '\nhttps://example.invalid/other']), \
                self.assertRaises(ValueError):
            cloud.preflight()

    def test_independent_current_reviews(self):
        qa = dict(head=self.head, base=self.base, agent='one', evidence='tests', verdict='PASS')
        reviewer = dict(qa, agent='two')
        checks.reviews(dict(QA=qa, Reviewer=reviewer), self.head, self.base)
        for record in [dict(QA=qa), dict(QA=qa, Reviewer=qa),
                       dict(QA=qa, Reviewer=dict(reviewer, head='previous')),
                       dict(QA=qa, Reviewer=dict(reviewer, base='previous')),
                       dict(QA=qa, Reviewer=dict(reviewer, verdict='CHANGES'))]:
            with self.assertRaises(ValueError):
                checks.reviews(record, self.head, self.base)

    def test_existing_draft_reused(self):
        existing = dict(self.pr, draft=True, html_url='fixture')
        with patch.object(cloud, 'git', side_effect=[self.branch, self.head, self.base, '', self.head, '']), \
                patch.object(cloud, 'preflight', return_value=self.base), patch.object(cloud, 'portable'), \
                patch.object(cloud, 'api', return_value=[existing]), patch.object(cloud, 'gh') as cli:
            cloud.draft('Title', 'body.md')
            cli.assert_not_called()
