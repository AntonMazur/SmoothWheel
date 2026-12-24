"""Create an isolated task, run the full local CI pipeline or refresh its review report."""
import argparse
from contextlib import contextmanager
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from uuid import uuid4

import ci
import plan

REVIEW = Path('artifacts/review')
SNAPSHOTS = Path('Tests/SmoothWheelAppCoreTests/Snapshots')
TIMINGS = ('nativeCallback', 'smoothCallback', 'backgroundRendererCallback', 'frameEmission')
COVERAGE = ('ScrollCore', 'ScrollEvents', 'ScrollTiming', 'SmoothWheelAppCore')
FILES = ('ScrollEngine.swift', 'SavedScrollPreset.swift', 'SavedPresetStore.swift')


def git(*args, cwd=None):
    return subprocess.check_output(['git', *args], cwd=cwd, text=True).rstrip('\n')


def metadata(cwd=None):
    return Path(git('rev-parse', '--absolute-git-dir', cwd=cwd))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name('.' + path.name + '.' + uuid4().hex)
    with temp.open('x') as stream:
        stream.write(value if isinstance(value, str) else json.dumps(value, indent=2) + '\n')
    temp.replace(path)


def start(slug, base=None):
    if not re.fullmatch('[a-z0-9]+(-[a-z0-9]+)*', slug):
        raise ValueError('Use a lowercase task name such as scroll-fix')
    root = Path.cwd()
    target = root.with_name(root.name + '-' + slug)
    branch = 'work/' + slug
    if os.path.lexists(target) or git('branch', '--list', branch):
        raise ValueError('Task branch or destination already exists')
    if base is None:
        git('fetch', '--no-tags', 'origin', 'refs/heads/main:refs/remotes/origin/main')
        base = 'refs/remotes/origin/main'
    revision = git('rev-parse', '--verify', '--end-of-options', base + '^{commit}')
    try:
        git('worktree', 'add', '-b', branch, str(target), revision)
        proposal = plan.create(slug, target / 'docs/plans')
        write(metadata(target) / 'smoothwheel-task.json',
              dict(branch=branch, base=revision, plan=str(proposal.relative_to(target))))
    except (OSError, subprocess.CalledProcessError, KeyboardInterrupt):
        print(f'Inspect git worktree list, {target} and {branch} before retrying. No automatic cleanup.', file=sys.stderr)
        raise
    print(f'{target}\nBase {revision}\nReview {proposal} and obtain approval before implementation.')
    return target


@contextmanager
def exclusive():
    with (metadata() / 'smoothwheel-review.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError('Verification or reporting already in progress') from None
        yield lock.fileno()


def clean():
    task = metadata() / 'smoothwheel-task.json'
    allowed = None
    if task.exists():
        config = json.loads(task.read_text())
        if git('branch', '--show-current') == config['branch']:
            allowed = '?? ' + config['plan']
    changes = git('status', '--porcelain=v1', '-z', '--untracked-files=all').split('\0')
    return not any(item and item != allowed for item in changes)


def inputs():
    paths = [Path('artifacts/stages.json')]
    for _, reports in ci.STAGES.values():
        paths.extend(map(Path, reports))
    paths.extend(sorted(Path('artifacts/tests').glob('*.comparison.json')))
    return {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths if p.is_file()}


def number(x):
    if type(x) not in (int, float) or not math.isfinite(x) or x < 0:
        raise ValueError('Invalid metric')
    return x


def collect(result, hashes, snapshots=None):
    def read(name):
        if name not in hashes:
            raise ValueError('Missing evidence')
        return json.loads(Path(name).read_text())

    stages = read('artifacts/stages.json')
    if stages['sha'] != result['sha']:
        raise ValueError('Stale CI report')
    for key in ci.STAGES:
        value = stages['stages'].get(key)
        result['stages'][key] = value if value in ('passed', 'failed') else 'pending'
    expected = {p.stem for p in (snapshots or SNAPSHOTS).glob('*.png')}
    comparisons = {Path(n).name.removesuffix('.comparison.json'): read(n)
                   for n in hashes if n.endswith('.comparison.json')}
    missing = sorted(expected - comparisons.keys())
    result['snapshots'] = dict(expected=len(expected), compared=len(comparisons), missing=missing)
    if comparisons:
        result['snapshots'].update(
            maxChangedPercent=100 * max(number(row['changedPixelFraction']) for row in comparisons.values()),
            maxMeanError=max(number(row['meanChannelError']) for row in comparisons.values()))
        if result['snapshots']['maxChangedPercent'] > 1 or result['snapshots']['maxMeanError'] > 1:
            result['issues'].append('Snapshot tolerance exceeded')
    if not expected or expected != comparisons.keys():
        result['issues'].append('Incomplete snapshot inventory')
    for name, (_, reports) in ci.STAGES.items():
        try:
            ci.evidence(reports)
        except (OSError, ValueError, ET.ParseError):
            result['issues'].append(f'Invalid or missing {name} evidence')
    if hashes.get('releases/SmoothWheel.zip') != stages.get('appSHA256'):
        result['issues'].append('Build digest mismatch')
    if 'artifacts/coverage/summary.json' in hashes:
        summary = read('artifacts/coverage/summary.json')
        for name in COVERAGE + FILES:
            item = (summary['modules'][name] if name in COVERAGE else
                    summary['files']['Sources/SmoothWheelAppCore/' + name])
            result['coverage'][name] = {key: number(item[key]) for key in ('covered', 'count', 'percent')}
    for file, keys in [('callbacks', TIMINGS), ('saved-presets', ('presetApplication',))]:
        path = f'artifacts/performance/{file}.json'
        if path in hashes:
            data = read(path)
            for key in keys:
                row = data[key] if file == 'callbacks' else data
                result['timings'][key] = {k: number(row[k]) for k in ('samples', 'p95Ms')}


def publish(result):
    lines = [f"# Local CI — {result['status']}", '', f"Revision `{result['sha']}`",
             f"Run `{result['run']}`", '', '## Stages']
    lines.extend(f'- {key} — {value}' for key, value in result['stages'].items())
    lines.extend(f'- {issue}' for issue in result['issues'])
    lines += ['', '## Coverage']
    for key, row in result['coverage'].items():
        lines.append(f"- {key} — {row['covered']}/{row['count']} ({row['percent']}%)")
    if not result['coverage']:
        lines.append('Pending')
    snap = result['snapshots']
    lines += ['', '## Snapshots']
    if snap:
        lines.append(f"{snap['compared']}/{snap['expected']} states compared.")
        if 'maxChangedPercent' in snap:
            lines.append(f"Worst change {snap['maxChangedPercent']:.6f}%, mean error up to {snap['maxMeanError']:.6f}/255.")
        lines.extend(f'- Missing {name}' for name in snap['missing'])
    else:
        lines.append('Pending')
    lines += ['', '## Optimized timings']
    for key in TIMINGS + ('presetApplication',):
        row = result['timings'].get(key)
        lines.append(f"- {key} — " + (f"{row['samples']} samples, p95 {row['p95Ms']:.6f} ms" if row else 'pending'))
    lines += ['', 'Physical validation pending. Publication not requested.', '']
    write(REVIEW / 'report.json', result)
    write(REVIEW / 'report.md', '\n'.join(lines))
    if result['status'] != 'running':
        print(f"{result['status']} — {REVIEW / 'report.md'}")
    return int(result['status'] != 'passed')


def run_ci(lock):
    return subprocess.run([sys.executable, 'scripts/ci.py'], pass_fds=(lock,)).returncode


def review(verify):
    with exclusive() as lock:
        state = metadata() / 'smoothwheel-verification.json'
        sha = git('rev-parse', 'HEAD')
        result = dict(sha=sha, run=uuid4().hex, status='failed', issues=[],
                      stages=dict.fromkeys(ci.STAGES, 'pending'), snapshots={}, timings={}, coverage={},
                      physicalValidation='pending', publication='not requested')
        try:
            if not clean():
                result['issues'].append('Uncommitted changes outside the local plan')
                return publish(result)
            if verify:
                state.unlink(missing_ok=True)
                publish(dict(result, status='running'))
                Path('artifacts/stages.json').unlink(missing_ok=True)
                code = run_ci(lock)
                if git('rev-parse', 'HEAD') != sha or not clean():
                    raise ValueError('Revision or inputs changed during verification')
                write(state, dict(sha=sha, run=result['run'], exitCode=code, hashes=inputs()))
            if not state.exists():
                raise ValueError('No completed verification')
            saved = json.loads(state.read_text())
            if saved['sha'] != sha or saved['hashes'] != inputs():
                result['issues'].append('Revision or evidence changed. Run verify again.')
                return publish(result)
            result['run'] = saved['run']
            collect(result, saved['hashes'])
            if saved['exitCode']:
                result['issues'].append('CI returned a failure')
            if not result['issues'] and all(v == 'passed' for v in result['stages'].values()):
                result['status'] = 'passed'
        except (OSError, ValueError, KeyError, TypeError, AttributeError, OverflowError, subprocess.CalledProcessError, KeyboardInterrupt):
            result['issues'].append('Missing, invalid or stale evidence. Verify a clean commit.')
        return publish(result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    new = commands.add_parser('start')
    new.add_argument('slug')
    new.add_argument('--base', help='Explicit local commit or ref for a dependent task')
    commands.add_parser('verify')
    commands.add_parser('report')
    os.chdir(ci.ROOT)
    args = parser.parse_args()
    try:
        if args.command == 'start':
            start(args.slug, args.base)
            return 0
        return review(args.command == 'verify')
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))


if __name__ == '__main__':
    sys.exit(main())
