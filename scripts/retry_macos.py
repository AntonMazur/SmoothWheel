"""Recover only hosted runner allocation failures in SmoothWheel's PR and push CI."""
import argparse
import json
import subprocess
import time

REPO = 'AntonMazur/SmoothWheel'
WORKFLOW = 'actions/workflows/ci.yml'
DELAYS = {1: 120, 2: 300}
UNASSIGNED = 'The job was not acquired by Runner of type hosted even after multiple attempts'


def api(path, *, post=False):
    command = ['gh', 'api', f'repos/{REPO}/{path}']
    if post:
        subprocess.run(command + ['--method', 'POST', '--silent'], check=True)
    else:
        return json.loads(subprocess.check_output(command))


def current(run):
    sha = run['head_sha']
    branch = run['head_branch']
    if run['event'] == 'push' and branch in ('main', 'develop'):
        return api(f'branches/{branch}')['commit']['sha'] == sha
    if run['event'] != 'pull_request' or len(run['pull_requests']) != 1:
        return False
    original = run['pull_requests'][0]
    pr = api(f"pulls/{original['number']}")
    return (pr['state'] == 'open' and pr['base']['ref'] in ('develop', 'main')
            and pr['head']['ref'] == branch and pr['head']['repo']['full_name'] == REPO
            and pr['head']['sha'] == original['head']['sha'] == sha
            and pr['base']['ref'] == original['base']['ref']
            and pr['base']['sha'] == original['base']['sha'])


def eligible(run_id, attempt):
    if attempt not in DELAYS:
        return False
    path = f'actions/runs/{run_id}'
    run = api(path)
    if not (run['id'] == run_id and run['run_attempt'] == attempt
            and run['status'] == 'completed' and run['conclusion'] == 'failure'
            and run['path'] == '.github/workflows/ci.yml'
            and run['repository']['full_name'] == REPO
            and run['head_repository']['full_name'] == REPO
            and run['workflow_id'] == api(WORKFLOW)['id']):
        return False
    jobs = api(f'{path}/attempts/{attempt}/jobs')
    if jobs['total_count'] != 1 or len(jobs['jobs']) != 1:
        return False
    job = jobs['jobs'][0]
    # GitHub reports the never-started job as cancelled inside a failed run.
    if not (job['name'] == 'macos' and job['labels'] == ['macos-26']
            and job['run_attempt'] == attempt and job['status'] == 'completed'
            and job['conclusion'] in ('failure', 'cancelled')
            and job['runner_id'] == 0 and job['runner_name'] == '' and job['steps'] == []):
        return False
    notes = api(f"check-runs/{job['id']}/annotations")
    if [n['message'] for n in notes if n['annotation_level'] == 'failure'] != [UNASSIGNED]:
        return False
    if not current(run):
        return False
    latest = api(f"{WORKFLOW}/runs?head_sha={run['head_sha']}&event={run['event']}&per_page=1")
    return bool(latest['workflow_runs']) and latest['workflow_runs'][0]['id'] == run_id


def recover(run_id, attempt):
    path = f'actions/runs/{run_id}'
    while eligible(run_id, attempt):
        delay = DELAYS[attempt]
        print(f'Run {run_id} attempt {attempt} had no runner. Rechecking in {delay}s.', flush=True)
        time.sleep(delay)
        if not eligible(run_id, attempt):
            break
        api(f'{path}/rerun-failed-jobs', post=True)
        print(f'Requested attempt {attempt + 1} of 3 for run {run_id}.', flush=True)
        if attempt == 2:
            return
        # Do not depend on a second workflow_run event from a token-triggered retry.
        attempt += 1
        for _ in range(40):
            time.sleep(30)
            run = api(path)
            if run['run_attempt'] == attempt and run['status'] == 'completed':
                break
            if run['run_attempt'] > attempt:
                return
        else:
            return
    print('No eligible retry. Original CI result stands.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run_id', type=int)
    parser.add_argument('attempt', type=int)
    args = parser.parse_args()
    recover(args.run_id, args.attempt)
