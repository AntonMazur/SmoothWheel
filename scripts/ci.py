"""Run independent checks sequentially, preserving evidence from every stage."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
# Run these main-queue deadlines away from synchronous AppKit fixtures.
ISOLATED_TESTS = (
    'displayFramesContinueWhileTargetProcessIsUnresponsive',
    'slowLookupDoesNotBlockInputAndStaleResultsCannotWin',
    'resolverKeepsValidSnapshotAcrossTransientFailuresAndStopsCleanly',
    'productionCoordinatorKeepsEmittingDuringBlockedTargetLookup',
    'diagnosticsCoalesceWritesAndRetainRoutingAndLatencyMeasurements',
)
REPORTS = ('functional', 'routing', 'ui', 'snapshots', 'rapidReplacementAndReducedMotionPreserveFocus',
           'switchRetargetingAndFailedEnableUseCommittedState',
           'saveRevealAndListEditsPreserveStateAndGeometry', 'samplesLiveSettingsTransitionFrames')
STAGES = {
    'tooling': ([sys.executable, 'scripts/tests/test_automation.py'], ['artifacts/tests/tooling.xml']),
    'tests': (['./scripts/test.sh'], ['artifacts/coverage/summary.json',
              'artifacts/tests/saved-presets-results.json', 'artifacts/tests/per-app-replay.json'] +
              [f'artifacts/tests/{name}-swift-testing.xml' for name in REPORTS]),
    'performance': (['./scripts/measure-engine.sh'], ['artifacts/performance/callbacks.json',
                                                     'artifacts/performance/saved-presets.json']),
    'build': (['./build.sh'], ['releases/SmoothWheel.zip']),
}


def prose_only(paths):
    return bool(paths) and all(p in ('README.md', 'CONTRIBUTING.md') or
                               (p.startswith('docs/') and p.endswith('.md')) for p in paths)


def links(paths):
    for name in paths:
        path = Path(name)
        if not path.is_file() or path.suffix != '.md':
            continue
        for link in re.findall(r'\]\(([^)\s]+)\)', path.read_text()):
            url = urlsplit(link)
            if not url.scheme and not url.netloc and url.path:
                target = ROOT / unquote(url.path).lstrip('/') if url.path.startswith('/') else path.parent / unquote(url.path)
                if not target.exists():
                    raise ValueError(f'Broken local link in {name}: {link}')


def evidence(paths):
    for name in paths:
        path = Path(name)
        if not path.is_file() or not path.stat().st_size:
            raise ValueError(f'Missing evidence: {name}')
        if path.suffix == '.json' and not json.loads(path.read_text()):
            raise ValueError(f'Empty report: {name}')
        if path.suffix == '.xml':
            root = ET.parse(path).getroot()
            cases = [case for case in root.iter('testcase') if case.find('skipped') is None]
            if (not cases or root.findall('.//failure') or root.findall('.//error') or
                    any(int(s.get('errors', 0)) or int(s.get('failures', 0)) for s in root.iter('testsuite'))):
                raise ValueError(f'No passing suite: {name}')
            names = [case.get('name', '').split('(', 1)[0] for case in cases]
            if path.name.startswith('routing-') and sorted(names) != sorted(ISOLATED_TESTS):
                raise ValueError('Expected each isolated test exactly once')
            if path.name.startswith('functional-') and set(names).intersection(ISOLATED_TESTS):
                raise ValueError('Isolated tests also ran in the functional process')



def run_stages(stages):
    results = {}
    for name, (command, reports) in stages.items():
        print(f'::group::{name}', flush=True)
        try:
            for report in reports:
                Path(report).unlink(missing_ok=True)
            subprocess.run(command, check=True)
            evidence(reports)
            results[name] = 'passed'
        except (ValueError, OSError, subprocess.CalledProcessError, ET.ParseError) as error:
            print(error, file=sys.stderr)
            results[name] = 'failed'
        print('::endgroup::', flush=True)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base')
    args = parser.parse_args()
    os.chdir(ROOT)
    os.environ.update(SMOOTHWHEEL_UI_SNAPSHOTS='1', CI='true')
    os.environ.pop('SMOOTHWHEEL_RECORD_SNAPSHOTS', None)
    Path('artifacts').mkdir(exist_ok=True)
    Path('artifacts/stages.json').unlink(missing_ok=True)
    sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    print(sha, platform.platform(), platform.machine(), flush=True)
    paths = []
    results = {}
    if args.base and re.fullmatch('[0-9a-f]{40}', args.base) and args.base != '0' * 40:
        diff = ['git', 'diff', '--no-renames', args.base, 'HEAD']
        raw = subprocess.run(diff + ['--name-only', '-z'], capture_output=True, check=True)
        paths = list(filter(None, os.fsdecode(raw.stdout).split('\0')))
        try:
            subprocess.run(diff + ['--check'], check=True)
            links(paths)
            results['diff-and-links'] = 'passed'
        except (ValueError, subprocess.CalledProcessError) as error:
            print(error)
            results['diff-and-links'] = 'failed'
    is_pr = os.getenv('GITHUB_EVENT_NAME') == 'pull_request'
    if is_pr or not prose_only(paths):
        subprocess.run(['swift', '--version'], check=True)
        subprocess.run(['xcodebuild', '-version'], check=True)
        results.update(run_stages(STAGES))
    report = dict(sha=sha, stages=results)
    if is_pr:
        pull = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())['pull_request']
        report['pullRequest'] = dict(repository=os.environ['GITHUB_REPOSITORY'], pr=str(pull['number']),
                                     head=pull['head']['sha'], base=pull['base']['sha'],
                                     run=os.environ['GITHUB_RUN_ID'], attempt=os.environ['GITHUB_RUN_ATTEMPT'])
    if results.get('build') == 'passed':
        report['appSHA256'] = hashlib.sha256(Path('releases/SmoothWheel.zip').read_bytes()).hexdigest()
    Path('artifacts/stages.json').write_text(json.dumps(report, indent=2))
    if summary := os.getenv('GITHUB_STEP_SUMMARY'):
        with open(summary, 'a') as output:
            print(f'## Checks for {sha}\n', file=output)
            for name, status in results.items():
                print(f'- {name} — {status}', file=output)
            coverage = Path('artifacts/coverage/summary.md')
            if 'tests' in results and coverage.exists():
                print(coverage.read_text(), file=output)
    return int(not results or any(status != 'passed' for status in results.values()))


if __name__ == '__main__':
    sys.exit(main())
