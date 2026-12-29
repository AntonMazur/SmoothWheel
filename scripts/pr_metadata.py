"""Classify, assign and verify metadata when creating or reusing a PR."""
import re

OWNER = 'AntonMazur'
REPO = OWNER + '/SmoothWheel'


def category(branch, base, paths):
    if (branch == 'develop' and base == 'main') or branch.startswith('release/') or \
            re.fullmatch(r'ci/prepare-\d+-\d+-\d+', branch):
        return 'release'
    if paths and all(p.startswith('docs/') or p in ('README.md', 'CONTRIBUTING.md', 'CHANGELOG.md')
                     for p in paths):
        return 'documentation'
    return 'bug' if branch.startswith('fix/') else 'enhancement'


def validate_body(body, label):
    sections = ['Change and scope', 'Verification', 'Independent reviews', 'Risk and recovery']
    if label == 'release':
        sections.append('Release status')
    # Template prompts are comments. Only text the reviewer can see counts.
    visible = re.sub(r'<!--.*?-->', '', body or '', flags=re.S)
    fields = re.split(r'^## (.+?)\s*$', visible, flags=re.M)
    values = dict(zip(fields[1::2], fields[2::2]))
    for section in sections:
        text = values.get(section, '').strip()
        if not text or re.fullmatch(r'@\S+', text) or text.lower() in ('todo', 'tbd', '...', 'pending'):
            raise ValueError(f'Fill in the PR template section "{section}"')


def assigned(pr):
    return any(person['login'] == OWNER for person in pr['assignees'])


def labeled(pr, label):
    return any(item['name'] == label for item in pr['labels'])


def validate_saved(pr, label):
    validate_body(pr['body'], label)
    if pr['user']['login'] != OWNER or not assigned(pr) or not labeled(pr, label):
        raise ValueError(f'Expected {OWNER} as author and assignee and the {label} label')


def apply_metadata(pr, label, gh):
    # Additive endpoints preserve labels and assignees chosen by maintainers.
    issue = f"repos/{REPO}/issues/{pr['number']}"
    if not labeled(pr, label):
        gh('api', issue + '/labels', '--method', 'POST', '-f', 'labels[]=' + label)
    if pr['user']['login'] == OWNER and not assigned(pr):
        gh('api', issue + '/assignees', '--method', 'POST', '-f', 'assignees[]=' + OWNER)
