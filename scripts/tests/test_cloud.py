"""Cloud gates work without live credentials. The real PR supplies the integration test."""
import json
from pathlib import Path
import unittest
from unittest.mock import patch

import cloud_checks as checks
import cloud
import pr_metadata as metadata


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

    def test_cloud_preflight_uses_run_scoped_access(self):
        url = 'https://github.com/' + checks.REPO + '.git'
        responses = {'': dict(id=checks.REPO_ID, permissions=dict(push=True)),
                     'pulls?state=open&per_page=1': [],
                     'actions/workflows/ci.yml/runs?per_page=1': dict(workflow_runs=[self.run]),
                     'actions/runs/11/artifacts': dict(artifacts=[])}
        with patch.object(cloud, 'git', side_effect=[url, url, '', self.base]) as git, \
                patch.object(checks.dev, 'git', return_value=self.base + '\trefs/heads/develop'), \
                patch.object(cloud, 'api', side_effect=responses.__getitem__) as api:
            self.assertEqual(cloud.preflight(), self.base)
            api.assert_any_call('actions/runs/11/artifacts')
            git.assert_any_call('remote', 'get-url', '--push', '--all', 'origin')

    def test_run_identity_and_status(self):
        checks.validate_run(self.pr, self.run)
        for change in [dict(status='queued'), dict(conclusion='failure'), dict(conclusion='cancelled'),
                       dict(conclusion='skipped'), dict(conclusion='neutral'),
                       dict(event='push'), dict(path='other'), dict(head_sha='old'),
                       dict(pull_requests=[]), dict(pull_requests=[dict(self.pr, number=9)]),
                       dict(pull_requests=[dict(self.pr, base=dict(sha='other'))])]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                checks.validate_run(self.pr, {**self.run, **change})

    def test_new_unbound_run_blocks_previous_success(self):
        newer = dict(self.run, id=12, pull_requests=[], status='queued', conclusion=None)
        with patch.object(checks.dev, 'git', side_effect=[self.head, self.branch, self.base + '\trefs/heads/develop']), \
                patch.object(checks, 'api', side_effect=[
                    self.pr, dict(workflow_runs=[newer, self.run])]):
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

    def test_download_receipt_matches_current_artifacts_and_merge(self):
        files = [dict(name=name, id=i, size_in_bytes=999, expired=False, digest='sha256:' + 'e'*64)
                 for i, name in enumerate(['SmoothWheel-test-evidence', 'SmoothWheel-local-build'], 1)]
        step = dict(name='Verify downloads ' + 'c'*40 + ' 1 2', conclusion='success')
        job = dict(name='macos', run_attempt=1, head_sha=self.head, conclusion='success', steps=[step])

        def verify(artifacts, macos):
            with patch.object(checks, 'api', side_effect=[dict(artifacts=artifacts), dict(jobs=[macos])]):
                return checks.verify_download_step(self.pr, self.run)

        self.assertEqual(verify(files, job)['artifacts'], [1, 2])
        for bad in [files[:1], files + files, [files[0], dict(files[1], expired=True)],
                    [dict(files[0], id=99), files[1]]]:
            with self.assertRaises(ValueError):
                verify(bad, job)
        for change in [dict(run_attempt=2), dict(steps=[]), dict(steps=[dict(step, conclusion='skipped')]),
                       dict(steps=[dict(step, name='Verify downloads ' + 'd'*40 + ' 1 2')])]:
            with self.assertRaises(ValueError):
                verify(files, {**job, **change})

    def example(self):
        body = '\n'.join(f'## {title}\nResult for {title}.' for title in
                         ['Change and scope', 'Verification', 'Independent reviews', 'Risk and recovery'])
        owner = dict(login=metadata.OWNER)
        return dict(self.pr, user=owner, draft=True, title='Title', body=body, html_url='fixture',
                    assignees=[owner], labels=[dict(name='enhancement')])

    def test_templates_require_visible_content(self):
        root = Path(__file__).resolve().parents[2] / '.github'
        for name, label in [('pull_request_template.md', 'bug'),
                            ('PULL_REQUEST_TEMPLATE/documentation.md', 'documentation'),
                            ('PULL_REQUEST_TEMPLATE/release.md', 'release')]:
            template = (root / name).read_text()
            for bad in ('', '@artifacts/body.md', template, template + '\nOne section only'):
                with self.subTest(name=name, bad=bad), self.assertRaises(ValueError):
                    metadata.validate_body(bad, label)
            metadata.validate_body(template.replace('<!--', 'Reviewed result.\n<!--'), label)
        with self.assertRaisesRegex(ValueError, 'Release status'):
            metadata.validate_body(self.example()['body'], 'release')

    def test_labels(self):
        for branch, base, paths, expected in [
            ('ci/prepare-0-5-1', 'develop', ['CHANGELOG.md', 'build.sh'], 'release'),
            ('develop', 'main', ['README.md'], 'release'),
            ('feature/readme', 'develop', ['README.md', 'docs/assets/demo.png'], 'documentation'),
            ('fix/pacing', 'develop', ['README.md', 'Sources/Wheel.swift'], 'bug'),
            ('ci/tooling', 'develop', ['scripts/cloud.py'], 'enhancement')]:
            with self.subTest(branch=branch):
                self.assertEqual(metadata.category(branch, base, paths), expected)

    def test_labeler_uses_all_pages_and_preserves_contributor_metadata(self):
        pr = dict(self.example(), changed_files=2, user=dict(login='contributor'),
                  labels=[dict(name='accessibility')], assignees=[])
        for page, expected in [([dict(filename='docs/guide.md')], 'documentation'),
                               ([dict(filename='docs/guide.md', previous_filename='code.py')], 'enhancement'),
                               ([], 'enhancement')]:
            pages = [[dict(filename='README.md')], page]
            with patch.object(cloud, 'gh', side_effect=[json.dumps(pr), json.dumps(pages), '']) as gh:
                metadata.label_open_pr(8, gh)
                self.assertIn('--paginate', gh.call_args_list[1].args)
                self.assertEqual(gh.call_count, 3)
                gh.assert_called_with('api', f'repos/{checks.REPO}/issues/8/labels',
                                      '--method', 'POST', '-f', 'labels[]=' + expected)

    def test_create_and_reuse_send_file_contents_and_check_saved_metadata(self):
        saved = self.example()
        empty = dict(saved, labels=[], assignees=[], body='Old')
        for pulls in ([], [empty], [dict(empty, draft=False)]):
            with self.subTest(pulls=pulls), \
                    patch.object(cloud, 'git', side_effect=[self.branch, self.head, self.base, '', self.head, '']) as git, \
                    patch.object(cloud, 'preflight', return_value=self.base), patch.object(cloud, 'portable'), \
                    patch.object(checks, 'pr_label', return_value='enhancement'), \
                    patch.object(Path, 'read_text', return_value=saved['body']), \
                    patch.object(cloud, 'api', side_effect=[pulls, saved]), \
                    patch.object(cloud, 'gh', side_effect=lambda *a: metadata.OWNER if 'user' in a else json.dumps(empty)) as cli:
                cloud.draft('Title', Path('body.md'))
                calls = [c.args for c in cli.call_args_list]
                self.assertEqual(any(c.args[0] == 'push' for c in git.call_args_list), not pulls)
                self.assertEqual(any('--undo' in c for c in calls), bool(pulls and not pulls[0]['draft']))
                self.assertTrue(any(('PATCH' if pulls else 'POST') in c and 'body=' + saved['body'] in c
                                    for c in calls))
                self.assertIn('labels[]=enhancement', calls[-2])
                self.assertIn('assignees[]=AntonMazur', calls[-1])

    def test_wrong_account_never_pushes(self):
        with patch.object(cloud, 'git', side_effect=[self.branch, self.head, self.base]) as git, \
                patch.object(cloud, 'preflight', return_value=self.base), \
                patch.object(checks, 'pr_label', return_value='enhancement'), \
                patch.object(Path, 'read_text', return_value=self.example()['body']), \
                patch.object(cloud, 'gh', return_value='other'), self.assertRaisesRegex(ValueError, 'Sign in'):
            cloud.draft('Title', Path('body.md'))
        self.assertFalse(any(c.args[0] == 'push' for c in git.call_args_list))

    def test_ready_requires_fresh_saved_body_label_assignment_and_author(self):
        pr = self.example()
        qa = dict(head=self.head, base=self.base, agent='one', evidence='tests', verdict='PASS')
        reviews = dict(QA=qa, Reviewer=dict(qa, agent='two'))
        for change in [dict(body='@artifacts/body.md'), dict(labels=[]), dict(assignees=[]),
                       dict(user=dict(login='other'))]:
            with self.subTest(change=change), \
                    patch.object(checks, 'current', side_effect=[(pr, self.run), ({**pr, **change}, self.run)]), \
                    patch.object(checks, 'verify_download_step', return_value={}), \
                    patch.object(checks, 'pr_label', return_value='enhancement'), self.assertRaises(ValueError):
                checks.verify(8, reviews)
