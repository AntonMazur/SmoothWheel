"""Prepare a local candidate from the checked revision. Never create a release or tag."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import zipfile

from ci import ROOT, STAGES, evidence

inventory = runpy.run_path(str(ROOT / 'scripts/package-source.py'))['inventory']
VERSION = r'(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}'
APP = 'SmoothWheel.zip'
SOURCE = 'SmoothWheel-source.zip'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def version_tuple(version):
    require(re.fullmatch(VERSION, version), 'Expected X.Y.Z')
    return tuple(map(int, version.split('.')))


def previous_tag(version, tags):
    current = version_tuple(version)
    releases = [(version_tuple(t[1:]), t) for t in tags if re.fullmatch('v' + VERSION, t)]
    require(releases, 'Fetch release tags before rehearsing')
    previous = max(releases)
    require(current > previous[0], 'Version already tagged or older than latest release')
    return previous[1]


def preflight(version, revision):
    require(revision == output('git', 'rev-parse', 'HEAD'), 'Wrong commit')
    require(not output('git', 'status', '--porcelain'), 'Use a clean checkout')
    require(output('git', 'rev-parse', '--is-shallow-repository') == 'false', 'Fetch full history and tags')
    tag = previous_tag(version, output('git', 'tag').splitlines())
    previous = output('git', 'show', f'{tag}:build.sh')
    build = re.search(r'<key>CFBundleVersion</key>\s*<string>([0-9]+)</string>', previous)
    require(build, 'Cannot determine previous build number')
    heading = re.search(r'^## (\S+)', Path('CHANGELOG.md').read_text(), re.M)
    require(heading and heading[1] == version, 'Changelog version mismatch')
    return int(build[1])


def metadata(info, arch, version, prior):
    require(arch == 'arm64', 'Expected Apple Silicon binary')
    require(info['CFBundleShortVersionString'] == version, 'Bundle version mismatch')
    require(info['CFBundleVersion'].isdigit() and int(info['CFBundleVersion']) > prior, 'Build must increase')
    require(info['LSMinimumSystemVersion'] == '13.0', 'Unexpected minimum macOS')
    require(info['CFBundleIdentifier'] == 'local.smoothwheel.app' and
            info['CFBundleExecutable'] == 'SmoothWheel', 'Unexpected app identity')


def verify_app(archive, version, prior):
    with tempfile.TemporaryDirectory() as sandbox:
        subprocess.run(['ditto', '-x', '-k', archive, sandbox], check=True)
        app = Path(sandbox) / 'SmoothWheel.app'
        contents = app / 'Contents'
        info = plistlib.loads((contents / 'Info.plist').read_bytes())
        arch = output('lipo', '-archs', contents / 'MacOS/SmoothWheel')
        metadata(info, arch, version, prior)
        for resource in ['SmoothWheelIcon.icns', 'ScrollTest.html', 'brand-mark.png', 'heading-aura.png']:
            require((contents / 'Resources' / resource).stat().st_size > 0, f'Missing {resource}')
        subprocess.run(['codesign', '--verify', '--strict', app], check=True)
        signature = subprocess.run(['codesign', '-dv', app], capture_output=True, text=True, check=True)
        require('Signature=adhoc' in signature.stderr, 'Unexpected signature')
    require(not Path(sandbox).exists(), 'Extraction directory still present')
    return info['CFBundleVersion']


def verify_source(archive):
    with zipfile.ZipFile(archive) as source:
        names = list(inventory())
        require(source.namelist() == ['SmoothWheel/' + n for n in names], 'Source inventory mismatch')
        for name in names:
            require(source.read('SmoothWheel/' + name) == (ROOT / name).read_bytes(), f'Changed source: {name}')


def manifest(directory, version):
    return ''.join(f'{hashlib.sha256((directory / name).read_bytes()).hexdigest()}  {name}\n'
                   for name in (APP, SOURCE, f'v{version}.json'))


def verify_manifest(directory, version):
    require(len(list(directory.iterdir())) == 4, 'Expected exactly four candidate files')
    require((directory / 'SHA256SUMS').read_text() == manifest(directory, version), 'Checksum mismatch')


def prepare(version, revision, prior):
    stages = json.loads(Path('artifacts/stages.json').read_text())
    require(stages['sha'] == revision and STAGES.keys() <= stages['stages'].keys()
            and all(status == 'passed' for status in stages['stages'].values()),
            'Full checks for this commit required')
    for _, reports in STAGES.values():
        evidence(reports)
    require(hashlib.sha256((Path('releases') / APP).read_bytes()).hexdigest() == stages['appSHA256'],
            'App ZIP changed after build')
    destination = Path('artifacts/candidate')
    require(not destination.exists(), 'Refusing to replace a candidate')
    subprocess.run(['./scripts/package-source.sh'], check=True)
    with tempfile.TemporaryDirectory(dir='artifacts') as temporary:
        stage = Path(temporary) / 'payload'
        stage.mkdir()
        for name in (APP, SOURCE):
            shutil.copyfile(Path('releases') / name, stage / name)
        subprocess.run([sys.executable, 'scripts/export-public-metrics.py', '--version', version,
                        '--output-dir', stage], check=True)
        build = verify_app(stage / APP, version, prior)
        verify_source(stage / SOURCE)
        (stage / 'SHA256SUMS').write_text(manifest(stage, version))
        verify_manifest(stage, version)
        report = dict(sha=revision, version=version, build=build, architecture='arm64',
                      signature='ad-hoc, not notarized', manifest=manifest(stage, version))
        Path('artifacts/release-check.json').write_text(json.dumps(report, indent=2))
        stage.rename(destination)
    print(json.dumps(report, indent=2))
    if os.getenv('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as stream:
            print(f"Candidate {version} ({build}) for {revision}, arm64, ad-hoc, not notarized.\n\n"
                  f"```\n{report['manifest']}```\nPhysical validation and publication pending.", file=stream)


if __name__ == '__main__':
    os.chdir(ROOT)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('version')
    parser.add_argument('revision')
    parser.add_argument('--preflight', action='store_true')
    args = parser.parse_args()
    try:
        prior = preflight(args.version, args.revision)
        if not args.preflight:
            prepare(args.version, args.revision, prior)
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        parser.error(str(error))
