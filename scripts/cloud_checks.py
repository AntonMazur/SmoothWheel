"""Validate a SmoothWheel PR against fresh macOS evidence and two independent reviews."""
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile

import ci
import dev
import pr_metadata
from pr_metadata import REPO

REPO_ID = 1458257768
BASE = 'develop'
WORKFLOW = '.github/workflows/ci.yml'


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def gh(*args):
    return subprocess.check_output(['gh', *map(str, args)], text=True).strip()


def api(path):
    return json.loads(gh('api', f'repos/{REPO}/{path}'.rstrip('/')))


def task(name):
    require(re.fullmatch(r'(feature|fix|ci|performance)/[a-z0-9]+(-[a-z0-9]+)*', name),
            'Expected feature/, fix/, ci/ or performance/ and a lowercase slug')
    return name


def pr_label(branch, base, head):
    paths = dev.git('diff', '--no-renames', '--name-only', '-z', base, head).rstrip('\0')
    return pr_metadata.category(branch, BASE, paths.split('\0') if paths else [])


def validate_pr(pr, number, branch, head, base):
    require(pr['number'] == number and pr['state'] == 'open' and not pr.get('auto_merge'),
            'Expected this open PR without auto-merge')
    for key, ref, sha in [('base', BASE, base), ('head', task(branch), head)]:
        side = pr[key]
        require(side['repo']['id'] == REPO_ID and side['ref'] == ref and side['sha'] == sha,
                f'Stale or unexpected {key}')
    require(pr['mergeable'] is True and re.fullmatch('[a-f0-9]{40}', pr['merge_commit_sha'] or ''),
            'Merge commit pending or conflicted')


def validate_run(pr, run):
    require(run['repository']['id'] == run['head_repository']['id'] == REPO_ID and
            run['event'] == 'pull_request' and run['path'] == WORKFLOW and
            run['head_sha'] == pr['head']['sha'] and run['head_branch'] == pr['head']['ref'],
            'Wrong repository, workflow or revision')
    require(any(link['number'] == pr['number'] and link['head']['sha'] == pr['head']['sha']
                and link['base']['sha'] == pr['base']['sha'] for link in run['pull_requests']),
            'Run does not cover the current PR and base')
    require(run['status'] == 'completed' and run['conclusion'] == 'success',
            f"CI {run['status']} / {run['conclusion']} — {run['html_url']}")


def remote_base():
    sha, ref = dev.git('ls-remote', '--exit-code', '--heads', 'origin', 'refs/heads/develop').split()
    require(ref == 'refs/heads/develop' and re.fullmatch('[a-f0-9]{40}', sha), 'Invalid develop reference')
    return sha


def current(number):
    head = dev.git('rev-parse', 'HEAD')
    pr = api(f'pulls/{number}')
    validate_pr(pr, number, dev.git('branch', '--show-current'), head, remote_base())
    runs = api(f'actions/workflows/ci.yml/runs?event=pull_request&head_sha={head}&per_page=100')
    # Never skip a pending run whose PR association is not available yet.
    run = max((row for row in runs['workflow_runs'] if row['head_branch'] == pr['head']['ref']),
              key=lambda row: row['id'], default=None)
    require(run, 'No associated run yet')
    validate_run(pr, run)
    return pr, run


def validate_evidence(pr, run):
    """Read only data in the temporary download. Load thresholds from our checkout."""
    report = json.loads(Path('artifacts/stages.json').read_text())
    expected = dict(repository=REPO, pr=str(pr['number']), head=pr['head']['sha'],
                    base=pr['base']['sha'], run=str(run['id']), attempt=str(run['run_attempt']))
    require(report['sha'] == pr['merge_commit_sha'] and report.get('pullRequest') == expected,
            'Stale merge, base, head, PR or run attempt')
    require(report['stages'] == dict.fromkeys(['diff-and-links', *ci.STAGES], 'passed'),
            'All five CI stages must pass')
    result = dict(sha=report['sha'], stages={}, issues=[], timings={}, coverage={})
    dev.collect(result, dev.inputs(), ci.ROOT / dev.SNAPSHOTS)
    require(not result['issues'] and result['snapshots']['compared'] >= 32, str(result['issues']))
    floors = runpy.run_path(str(ci.ROOT / 'scripts/coverage-report.py'))['FLOORS']
    for key, floor in floors.items():
        metric = result['coverage'][key]
        require(0 < metric['covered'] <= metric['count'] and
                round(100 * metric['covered'] / metric['count'], 2) == metric['percent'] >= floor,
                f'Invalid coverage for {key}')
    for key in (*dev.TIMINGS, 'presetApplication'):
        timing = result['timings'][key]
        require(timing['samples'] >= 1000 and timing['p95Ms'] <= (10 if key == 'presetApplication' else 2),
                f'Invalid timing for {key}')
    return result


def reviews(records, head, base):
    require(set(records) == {'QA', 'Reviewer'}, 'Both reviews required')
    agents = set()
    for role, record in records.items():
        require(record['head'] == head and record['base'] == base and record['verdict'] == 'PASS'
                and record['evidence'].strip() and record['agent'].strip(), f'Missing or stale {role} PASS')
        agents.add(record['agent'].strip().casefold())
    require(len(agents) == 2, 'Reviews must be independent')


def verify_download_step(pr, run):
    # Cloud can read run metadata even when downloading archives is prohibited.
    artifacts = api(f"actions/runs/{run['id']}/artifacts")['artifacts']
    ids = []
    for name in ('SmoothWheel-test-evidence', 'SmoothWheel-local-build'):
        matches = [a for a in artifacts if a['name'] == name]
        require(len(matches) == 1, f'Missing or ambiguous {name}')
        artifact = matches[0]
        require(artifact['expired'] is False and artifact['size_in_bytes'] > 0
                and re.fullmatch(r'sha256:[a-f0-9]{64}', artifact['digest'] or ''),
                f'Expired or invalid {name}')
        ids.append(artifact['id'])
    require(ids[0] != ids[1], 'Duplicate artifact ID')
    jobs = api(f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs")['jobs']
    expected = f"Verify downloads {pr['merge_commit_sha']} {ids[0]} {ids[1]}"
    require(any(job['name'] == 'macos' and job['conclusion'] == 'success'
                and job['run_attempt'] == run['run_attempt'] and job['head_sha'] == run['head_sha']
                and any(step['name'] == expected and step['conclusion'] == 'success'
                        for step in job['steps']) for job in jobs), 'Missing macOS download validation')
    return dict(sha=pr['merge_commit_sha'], artifacts=ids, verifiedBy='macos')


def download(pr, run):
    root = Path.cwd()
    with tempfile.TemporaryDirectory() as temp:
        for name, folder in [('SmoothWheel-test-evidence', 'artifacts'), ('SmoothWheel-local-build', 'releases')]:
            gh('run', 'download', run['id'], '--repo', REPO, '--name', name, '--dir', Path(temp) / folder)
        try:
            os.chdir(temp)
            result = validate_evidence(pr, run)
        finally:
            os.chdir(root)
    return result


def verify(number, records=None, download_again=False):
    pr, run = current(number)
    result = verify_download_step(pr, run)
    if download_again:
        result.update(download(pr, run))
    if records is not None:
        reviews(records, pr['head']['sha'], pr['base']['sha'])
    latest, latest_run = current(number)
    require(latest['merge_commit_sha'] == pr['merge_commit_sha'] and
            (latest_run['id'], latest_run['run_attempt']) == (run['id'], run['run_attempt']),
            'PR or run changed during verification')
    if records is not None:
        label = pr_label(latest['head']['ref'], latest['base']['sha'], latest['head']['sha'])
        pr_metadata.validate_saved(latest, label)
    result.update(pr=number, head=pr['head']['sha'], base=pr['base']['sha'], url=run['html_url'],
                  reviews='passed' if records is not None else 'pending')
    return result
