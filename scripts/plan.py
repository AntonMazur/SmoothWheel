"""Create a local review plan, or validate its measurable criteria before review."""
import argparse
from datetime import date
from pathlib import Path
import re

PLANS = Path(__file__).resolve().parents[1] / 'docs/plans'


def create(name, directory=PLANS):
    if not re.fullmatch('[a-z0-9]+(-[a-z0-9]+)*', name):
        raise ValueError('Use a lowercase slug such as scroll-fix')
    target = directory / f'{date.today()}-{name}.md'
    template = (directory / 'TEMPLATE.md').read_text()
    with target.open('x') as stream:
        stream.write(template.replace('<short name>', name.replace('-', ' ')))
    return target


def validate(text):
    for heading in ('Status and scope', 'Behavior and acceptance criteria',
                    'Design proposal and approval', 'Verification plan', 'Measured results'):
        if f'## {heading}\n' not in text:
            raise ValueError(f'Missing section: {heading}')
    criteria = text.split('## Behavior and acceptance criteria')[1].split('\n## ')[0]
    rows = [line.strip('|').split('|') for line in criteria.splitlines() if line.startswith('| AC-')]
    if not rows or any(len(row) != 5 or not all(field.strip() for field in row) for row in rows):
        raise ValueError('Fill each criterion, baseline, target and evidence field. Remove unused rows.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    command = parser.add_mutually_exclusive_group(required=True)
    command.add_argument('slug', nargs='?')
    command.add_argument('--check', type=Path)
    args = parser.parse_args()
    try:
        if args.check:
            validate(args.check.read_text())
            print('Plan structure and criteria complete. Review approval separately.')
        else:
            print(create(args.slug))
    except (ValueError, OSError) as error:
        parser.error(str(error))
