"""Package only tracked public inputs from the local source tree."""
from pathlib import Path
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PUBLIC = {'Package.swift', 'README.md', 'LICENSE', 'CHANGELOG.md', 'CONTRIBUTING.md',
          'AGENTS.md', 'build.sh', 'ScrollTest.html', 'Resources', 'design',
          'THIRD_PARTY_NOTICES.md', 'Sources', 'Tests', 'scripts', 'docs', '.github', '.gitignore'}


def inventory(root=ROOT):
    tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=root).decode().split('\0')
    for name in sorted(filter(None, tracked)):
        path = Path(name)
        if path.parts[0] not in PUBLIC or {'downloads', 'qa', '.DS_Store', '__pycache__'} & set(path.parts):
            continue
        if name.startswith('docs/plans/') and name != 'docs/plans/TEMPLATE.md':
            continue
        source = root / path
        if (not source.is_file() or source.resolve() != source or
                any(part.startswith('.env') for part in path.parts)):
            raise ValueError(f'Unexpected source entry: {name}')
        yield name


if __name__ == '__main__':
    releases = ROOT / 'releases'
    releases.mkdir(exist_ok=True)
    with zipfile.ZipFile(releases / 'SmoothWheel-source.zip', 'w', zipfile.ZIP_DEFLATED) as archive:
        for name in inventory():
            archive.write(ROOT / name, 'SmoothWheel/' + name)
    print('Packaged tracked native app sources.')
