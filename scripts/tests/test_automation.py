"""Exercise the same plan, CI and shipping checks used in workflows."""
from contextlib import redirect_stdout, redirect_stderr
from io import StringIO
import hashlib
import json
import os
from unittest.mock import patch
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
import ci
import cloud_checks as cloud
from coverage_paths import APP_FILES, file_coverage
import dev
import plan
from test_retry_macos import RetryTests

release = runpy.run_path(str(SCRIPTS / 'verify-release.py'))


class AutomationTests(unittest.TestCase):
    def test_build_runs_only_for_pull_requests(self):
        workflows = ci.ROOT / '.github/workflows'
        build = (workflows / 'ci.yml').read_text()
        self.assertEqual([line for line in build.splitlines() if line.startswith('on:')],
                         ['on: pull_request'])
        self.assertFalse((workflows / 'pr-labels.yml').exists())

    def test_coverage_requires_exact_unique_nested_path(self):
        name = 'ScrollEngine.swift'
        path = 'Sources/SmoothWheelAppCore/Engine/' + name
        other = 'Sources/Other/' + name
        with patch.dict(APP_FILES, {name: path}):
            self.assertEqual(file_coverage({path: 42}, name), 42)
            for files in ({}, {other: 42}, {path: 42, other: 99}):
                with self.subTest(files=files), self.assertRaises(ValueError):
                    file_coverage(files, name)

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def workspace(self):
        repo = self.root / 'source'
        repo.mkdir()
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(repo)
        self.enter_git_fixture()
        Path('docs/plans').mkdir(parents=True)
        shutil.copy(plan.PLANS / 'TEMPLATE.md', 'docs/plans')
        Path('.gitignore').write_text('/artifacts/\n/releases/\n')
        dev.SNAPSHOTS.mkdir(parents=True)
        (dev.SNAPSHOTS / 'sample.png').write_bytes(b'fixture')
        Path('scripts').mkdir()
        Path('scripts/ci.py').write_text("raise SystemExit(1)\n")
        dev.git('add', '.')
        dev.git('commit', '-qm', 'fixture')
        return repo

    def enter_git_fixture(self):
        dev.git('init', '-q', '-b', 'main')
        dev.git('config', 'user.name', 'Local fixture')
        dev.git('config', 'user.email', 'fixture@example.invalid')
        dev.git('config', 'commit.gpgsign', 'false')
        dev.git('config', 'core.hooksPath', '/dev/null')

    def test_start_isolated(self):
        repo = self.workspace()
        remote = self.root / 'origin.git'
        dev.git('clone', '-q', '--bare', '.', str(remote))
        dev.git('remote', 'add', 'origin', str(remote))
        Path('draft').write_text('staged')
        dev.git('add', 'draft')
        Path('draft').write_text('unstaged')
        Path('notes').write_text('local')
        def fingerprint():
            return (dev.git('status', '--porcelain'), dev.git('show', ':draft'),
                    Path('draft').read_bytes(), Path('notes').read_bytes(), dev.git('rev-parse', 'HEAD'))
        original = fingerprint()
        target = dev.start('sample')
        self.assertEqual(original, fingerprint())
        self.assertEqual(target.parent, repo.parent.resolve())
        self.assertEqual(dev.git('branch', '--show-current', cwd=target), 'work/sample')
        with self.assertRaises(ValueError):
            dev.start('sample')
        os.chdir(target)
        self.assertTrue(dev.clean())
        self.assertEqual(len(list(Path('docs/plans').glob('*-sample.md'))), 1)
        Path('extra').touch()
        self.assertFalse(dev.clean())

    def test_start_failure_preserves_files(self):
        self.workspace()
        for slug in ('../bad', '-oops', 'x/y'):
            with self.assertRaises(ValueError):
                dev.start(slug)
        existing = self.root / 'source-existing'
        existing.mkdir()
        with self.assertRaises(ValueError):
            dev.start('existing', 'HEAD')
        dev.git('remote', 'add', 'origin', str(self.root / 'missing.git'))
        dev.git('update-ref', 'refs/remotes/origin/main', 'HEAD')
        with self.assertRaises(subprocess.CalledProcessError):
            dev.start('offline')
        self.assertFalse((self.root / 'source-offline').exists())
        with patch.object(plan, 'create', side_effect=OSError('interrupted')), self.assertRaises(OSError):
            dev.start('partial', 'HEAD')
        self.assertTrue((self.root / 'source-partial/docs/plans/TEMPLATE.md').is_file())

    def stage_fixture(self, failed=False):
        for _, reports in ci.STAGES.values():
            for name in reports:
                p = Path(name)
                p.parent.mkdir(parents=True, exist_ok=True)
                if p.suffix == '.xml':
                    names = ci.ISOLATED_TESTS if p.name.startswith('routing-') else ('example',)
                    p.write_text('<testsuite>' + ''.join(f'<testcase name="{n}"/>' for n in names) + '</testsuite>')
                else:
                    p.write_text('{"secret":"PRIVATE"}')
        coverage = dict(covered=9, count=10, percent=90)
        dev.write(Path('artifacts/coverage/summary.json'), dict(
            modules=dict.fromkeys(dev.COVERAGE, coverage),
            files={APP_FILES[name]: coverage for name in dev.FILES}))
        timing = dict(samples=1200, p95Ms=0.42, note='PRIVATE')
        dev.write(Path('artifacts/performance/callbacks.json'), dict.fromkeys(dev.TIMINGS, timing))
        dev.write(Path('artifacts/performance/saved-presets.json'), timing)
        dev.write(Path('artifacts/tests/sample.comparison.json'), dict(changedPixelFraction=0.003, meanChannelError=0.2))
        stages = dict.fromkeys(ci.STAGES, 'passed')
        if failed:
            stages['tests'] = 'failed'
        dev.write(Path('artifacts/stages.json'), dict(sha=dev.git('rev-parse', 'HEAD'), stages=stages,
                  appSHA256=dev.inputs()['releases/SmoothWheel.zip']))
        return int(failed)

    def fixture_verify(self, callback):
        with patch.object(dev, 'run_ci', lambda lock: callback()):
            return dev.review(True)

    def test_verify_report_and_tampering(self):
        self.workspace()
        self.assertEqual(self.fixture_verify(self.stage_fixture), 0)
        report = dev.REVIEW / 'report.json'
        original = report.read_text()
        self.assertEqual(dev.review(False), 0)
        self.assertEqual(original, report.read_text())
        self.assertNotIn('PRIVATE', original)
        self.assertNotIn(str(self.root), original)
        data = json.loads(original)
        self.assertEqual(data['timings']['nativeCallback'], dict(samples=1200, p95Ms=0.42))
        self.assertEqual(data['timings']['assignedCallback'], dict(samples=1200, p95Ms=0.42))
        self.assertEqual(data['coverage']['ScrollCore']['covered'], 9)
        self.assertAlmostEqual(data['snapshots']['maxChangedPercent'], 0.3)
        Path('artifacts/performance/callbacks.json').write_text('{}')
        self.assertEqual(dev.review(False), 1)
        self.assertEqual(json.loads(report.read_text())['status'], 'failed')

    def test_incomplete_and_failed_checks(self):
        self.workspace()
        self.assertEqual(dev.review(False), 1)
        for name in ['artifacts/tests/sample.comparison.json', 'artifacts/tests/tooling.xml',
                     'artifacts/coverage/summary.json', 'releases/SmoothWheel.zip']:
            def incomplete():
                self.stage_fixture()
                Path(name).unlink()
                return 0
            self.assertEqual(self.fixture_verify(incomplete), 1)
        self.assertEqual(self.fixture_verify(lambda: self.stage_fixture(True)), 1)
        self.assertEqual(dev.review(False), 1)
        self.assertEqual(dev.review(True), 1)

    def test_dirty_revision_and_exclusive_lock(self):
        self.workspace()
        with dev.exclusive(), self.assertRaises(ValueError):
            dev.review(True)
        self.assertEqual(self.fixture_verify(self.stage_fixture), 0)
        dev.git('commit', '-q', '--allow-empty', '-m', 'different revision')
        self.assertEqual(dev.review(False), 1)
        def changing():
            self.stage_fixture()
            Path('unexpected').touch()
            return 0
        self.assertEqual(self.fixture_verify(changing), 1)
        self.assertEqual(dev.review(True), 1)

    def test_plan(self):
        shutil.copy(plan.PLANS / 'TEMPLATE.md', self.root)
        path = plan.create('scroll-fix', self.root)
        original = path.read_text()
        with self.assertRaises(FileExistsError):
            plan.create('scroll-fix', self.root)
        self.assertEqual(path.read_text(), original)
        with self.assertRaises(ValueError):
            plan.validate(original)
        complete = original.replace('| | | | |', '| behavior | baseline | target | report |')
        plan.validate(complete)
        with self.assertRaises(ValueError):
            plan.validate(complete.replace('target | report', 'target | '))
        with self.assertRaises(ValueError):
            plan.create('../escape', self.root)

    def test_paths(self):
        self.assertTrue(ci.prose_only(['docs/TESTING.md', 'README.md']))
        for path in ('docs/metrics/v1.json', 'scripts/test.sh', 'Package.swift',
                     '.github/workflows/ci.yml', 'CHANGELOG.md', 'unknown'):
            self.assertFalse(ci.prose_only(['README.md', path]))
        self.assertFalse(ci.prose_only([]))
        page = self.root / 'page.md'
        page.write_text('[wrong](missing.md)')
        with self.assertRaises(ValueError):
            ci.links([str(page)])

    def test_stages(self):
        stale = self.root / 'stale.json'
        stale.write_text('{"old":true}')
        with redirect_stdout(StringIO()), redirect_stderr(StringIO()):
            results = ci.run_stages({
                'tests': ([sys.executable, '-c', 'exit(1)'], []),
                'missing': (['true'], [stale]),
                'build': (['true'], []),
            })
        self.assertEqual(results, dict(tests='failed', missing='failed', build='passed'))
        self.assertFalse(stale.exists())

    def test_empty_suite(self):
        xml = self.root / 'routing-swift-testing.xml'
        xml.write_text('<testsuites><testsuite><testcase/></testsuite></testsuites>')
        with self.assertRaises(ValueError):
            ci.evidence([xml])

    def test_isolated_report_requires_both_main_queue_tests(self):
        xml = self.root / 'routing-swift-testing.xml'
        names = ('displayFramesContinueWhileTargetProcessIsUnresponsive',
                 'slowLookupDoesNotBlockInputAndStaleResultsCannotWin',
                 'resolverKeepsValidSnapshotAcrossTransientFailuresAndStopsCleanly',
                 'productionCoordinatorKeepsEmittingDuringBlockedTargetLookup',
                 'diagnosticsCoalesceWritesAndRetainRoutingAndLatencyMeasurements')
        cases = [f'<testcase name="{name}()"/>' for name in names]
        report = '<testsuite>' + ''.join(cases) + '</testsuite>'
        xml.write_text(report)
        ci.evidence([xml])
        functional = self.root / 'functional-swift-testing.xml'
        functional.write_text(report)
        with self.assertRaises(ValueError):
            ci.evidence([functional])
        for name, case in zip(names[-2:], cases[-2:]):
            for replacement in ('', f'<testcase name="{name}()"><skipped/></testcase>', case * 2):
                with self.subTest(name=name, replacement=replacement):
                    xml.write_text(report.replace(case, replacement))
                    with self.assertRaises(ValueError):
                        ci.evidence([xml])

    def test_version(self):
        tags = ['v0.9.0', 'v0.10.0', 'nightly']
        self.assertEqual(release['previous_tag']('0.11.0', tags), 'v0.10.0')
        for version in ['0.10.0', '0.9.1', '../escape', '01.1.2']:
            with self.assertRaises(ValueError):
                release['previous_tag'](version, tags)

    def test_metadata(self):
        info = dict(CFBundleVersion='22', CFBundleShortVersionString='0.5.0',
                    LSMinimumSystemVersion='13.0', CFBundleIdentifier='local.smoothwheel.app',
                    CFBundleExecutable='SmoothWheel')
        release['metadata'](info, 'arm64', '0.5.0', 21)
        for args in [('x86_64', '0.5.0', 21), ('arm64', '0.6.0', 21), ('arm64', '0.5.0', 22)]:
            with self.assertRaises(ValueError):
                release['metadata'](info, *args)

    def test_manifest(self):
        for name in ('SmoothWheel.zip', 'SmoothWheel-source.zip', 'v0.5.0.json'):
            (self.root / name).write_text(name)
        (self.root / 'SHA256SUMS').write_text(release['manifest'](self.root, '0.5.0'))
        release['verify_manifest'](self.root, '0.5.0')
        (self.root / 'SmoothWheel.zip').write_text('tampered')
        with self.assertRaisesRegex(ValueError, 'Checksum'):
            release['verify_manifest'](self.root, '0.5.0')

    def test_rehearsal(self):
        # No network, repository mutations, or release artifacts outside the fixture.
        previous = Path.cwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        Path('releases').mkdir()
        Path('artifacts').mkdir()
        Path('releases/SmoothWheel.zip').write_bytes(b'fixture')
        stages = dict(sha='fixture', stages={key: 'passed' for key in ci.STAGES},
                      appSHA256=hashlib.sha256(b'fixture').hexdigest())
        status = Path('artifacts/stages.json')

        def command(args, check):
            self.assertTrue(check)
            if args == ['./scripts/package-source.sh']:
                Path('releases/SmoothWheel-source.zip').write_bytes(b'source')
            else:
                self.assertEqual(args[1], 'scripts/export-public-metrics.py')
                (args[-1] / 'v0.5.0.json').write_text('{}')

        prepare = release['prepare']
        status.write_text(json.dumps(dict(stages, stages={'tests': 'failed'})))
        with self.assertRaisesRegex(ValueError, 'Full checks'):
            prepare('0.5.0', 'fixture', 21)
        self.assertFalse(Path('artifacts/candidate').exists())
        status.write_text(json.dumps(stages))
        with patch.dict(prepare.__globals__, evidence=lambda _: None, verify_app=lambda *_: '22',
                        verify_source=lambda _: None), patch('subprocess.run', command), \
                patch.dict(os.environ, GITHUB_STEP_SUMMARY=''), redirect_stdout(StringIO()):
            prepare('0.5.0', 'fixture', 21)
            with self.assertRaisesRegex(ValueError, 'replace'):
                prepare('0.5.0', 'fixture', 21)
        release['verify_manifest'](Path('artifacts/candidate'), '0.5.0')
        self.assertEqual(json.loads(Path('artifacts/release-check.json').read_text())['build'], '22')

    def test_export_filters_fields_and_counts_routing(self):
        export = runpy.run_path(str(SCRIPTS / 'export-public-metrics.py'))['main']
        for folder in ('tests', 'performance', 'coverage'):
            (self.root / 'artifacts' / folder).mkdir(parents=True)
        tests = self.root / 'artifacts/tests'
        for name in ('functional', 'routing', 'ui', 'snapshots'):
            (tests / f'{name}-swift-testing.xml').write_text(
                '<testsuites><testsuite><testcase/><testcase><skipped/></testcase></testsuite></testsuites>')
        coverage = {'modules': {}, 'files': {APP_FILES['ScrollEngine.swift']: {}}}
        (self.root / 'artifacts/coverage/summary.json').write_text(json.dumps(coverage))
        data = dict(samples=1000, p50Ms=0.1, p95Ms=0.2, maximumMs=0.3, private='excluded')
        perf = self.root / 'artifacts/performance'
        paths = ('nativeCallback', 'smoothCallback', 'backgroundRendererCallback', 'frameEmission', 'private')
        (perf / 'callbacks.json').write_text(json.dumps(dict.fromkeys(paths, data)))
        (perf / 'saved-presets.json').write_text(json.dumps(
            dict(data, warmups=100, storedRecords=50, budgetP95Ms=10)))
        transitions = {key: dict(frames=10, verticalDriftPt=0, departingDriftPt=0, missingCheckmarkFrames=0)
                       for key in ('saveRow', 'deleteRow', 'rename')}
        (tests / 'saved-presets-results.json').write_text(json.dumps({
            'transition-frames-' + mode: dict(rateHz=120, transitions=transitions)
            for mode in ('light', 'dark')}))
        args = ['export', '--version', '1.0.0', '--output-dir', str(self.root)]
        with patch.dict(export.__globals__, ROOT=self.root), patch.object(sys, 'argv', args), \
                patch('subprocess.check_output', return_value='Xcode fixture'), redirect_stdout(StringIO()):
            export()
        report = (self.root / 'v1.0.0.json').read_text()
        self.assertNotIn('excluded', report)
        self.assertNotIn('"private"', report)
        self.assertEqual(json.loads(report)['validation']['functionalTestsPassed'], 2)
        self.assertEqual(json.loads(report)['validation']['uiTestsPassed'], 2)

    def test_cloud_evidence(self):
        self.workspace()
        self.stage_fixture()
        path = Path('artifacts/stages.json')
        report = json.loads(path.read_text())
        report['stages']['diff-and-links'] = 'passed'
        report['pullRequest'] = dict(repository=cloud.REPO, pr='10', head='a'*40, base='b'*40,
                                     run='12', attempt='1')
        pr = dict(number=10, head=dict(sha='a'*40), base=dict(sha='b'*40), merge_commit_sha=report['sha'])
        run = dict(id=12, run_attempt=1)
        for image in (ci.ROOT / dev.SNAPSHOTS).glob('*.png'):
            dev.write(Path('artifacts/tests') / (image.stem + '.comparison.json'),
                      dict(changedPixelFraction=0, meanChannelError=0))
        Path('artifacts/tests/sample.comparison.json').unlink()
        dev.write(path, report)
        self.assertEqual(cloud.validate_evidence(pr, run)['issues'], [])
        for key in report['pullRequest']:
            with self.subTest(key=key), self.assertRaises(ValueError):
                dev.write(path, dict(report, pullRequest=dict(report['pullRequest'], **{key: 'stale'})))
                cloud.validate_evidence(pr, run)
        dev.write(path, report)
        Path('artifacts/tests/routing-swift-testing.xml').unlink()
        with self.assertRaises(ValueError):
            cloud.validate_evidence(pr, run)

    def test_private_source(self):
        archive = self.root / 'source.zip'
        with zipfile.ZipFile(archive, 'w') as output:
            output.writestr('SmoothWheel/docs/private.env', 'fixture')
        with self.assertRaisesRegex(ValueError, 'inventory'):
            release['verify_source'](archive)


if __name__ == '__main__':
    from test_cloud import CloudTests
    tests = unittest.defaultTestLoader.loadTestsFromTestCase(AutomationTests)
    tests.addTests(unittest.defaultTestLoader.loadTestsFromTestCase(RetryTests))
    tests.addTests(unittest.defaultTestLoader.loadTestsFromTestCase(CloudTests))
    names = [case.id() for case in tests]
    result = unittest.TextTestRunner(verbosity=2).run(tests)
    suite = ET.Element('testsuite', tests=str(result.testsRun), errors=str(len(result.errors)),
                       failures=str(len(result.failures)))
    failed = {test.id(): reason for test, reason in result.errors + result.failures}
    for name in names:
        case = ET.SubElement(suite, 'testcase', name=name)
        if name in failed:
            ET.SubElement(case, 'failure').text = failed[name]
    report = ci.ROOT / 'artifacts/tests/tooling.xml'
    report.parent.mkdir(parents=True, exist_ok=True)
    ET.ElementTree(suite).write(report)
    sys.exit(not result.wasSuccessful())
