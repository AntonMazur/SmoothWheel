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
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
import ci
import plan

release = runpy.run_path(str(SCRIPTS / 'verify-release.py'))


class AutomationTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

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
        coverage = {'modules': {}, 'files': {'Sources/SmoothWheelAppCore/ScrollEngine.swift': {}}}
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

    def test_private_source(self):
        archive = self.root / 'source.zip'
        with zipfile.ZipFile(archive, 'w') as output:
            output.writestr('SmoothWheel/docs/private.env', 'fixture')
        with self.assertRaisesRegex(ValueError, 'inventory'):
            release['verify_source'](archive)


if __name__ == '__main__':
    tests = unittest.defaultTestLoader.loadTestsFromTestCase(AutomationTests)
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
