"""Run the approved Cloud task in its existing checkout. Never merge or publish."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import xml.etree.ElementTree as ET

import ci
import cloud_checks as checks
from cloud_checks import BASE, REPO, api, gh, require, task
from dev import git, write
import plan
import pr_metadata


def preflight():
    remote = git('remote', 'get-url', 'origin')
    allowed = {f'https://github.com/{REPO}', f'git@github.com:{REPO}'}
    require(remote.removesuffix('.git') in allowed and git('remote', 'get-url', '--push', '--all', 'origin') == remote,
            'Check origin including its push URL')
    repo = api('')
    require(repo['id'] == checks.REPO_ID and repo['permissions']['push'], 'Push access required')
    api('pulls?state=open&per_page=1')
    # Some Cloud policies permit only artifacts scoped to an individual run.
    runs = api('actions/workflows/ci.yml/runs?per_page=1')['workflow_runs']
    if runs:
        api(f"actions/runs/{runs[0]['id']}/artifacts")
    git('fetch', '--no-tags', 'origin', 'refs/heads/develop:refs/remotes/origin/develop')
    base = git('rev-parse', 'origin/develop')
    require(base == checks.remote_base(), 'Fetch develop again')
    print(REPO, BASE, base)
    return base


def start(branch):
    task(branch)
    require(not git('status', '--porcelain'), 'Preserve existing work before starting')
    base = preflight()
    if git('branch', '--show-current') != branch:
        require(not git('ls-remote', '--heads', 'origin', 'refs/heads/' + branch),
                'Existing remote task. Resume its branch and PR explicitly')
        git('switch', '-c', branch, base)
    require(git('rev-parse', 'HEAD') == base, 'Existing work. Resume instead of starting again')
    folder = Path(git('rev-parse', '--absolute-git-dir')) / 'smoothwheel-plans' / branch
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / 'plan.md'
    if not path.exists():
        write(path, (plan.PLANS / 'TEMPLATE.md').read_text().replace('<short name>', branch))
    print('Review before implementation:', path)


def portable(base):
    subprocess.run(['git', 'diff', '--no-renames', '--check', base, 'HEAD'], check=True)
    ci.links(git('diff', '--no-renames', '--name-only', base, 'HEAD').splitlines())
    subprocess.run([sys.executable, 'scripts/tests/test_automation.py'], check=True)
    subprocess.run([sys.executable, 'scripts/generate-design-tokens.py', '--check'], check=True)


def draft(title, body):
    branch = task(git('branch', '--show-current'))
    base = preflight()
    head = git('rev-parse', 'HEAD')
    require(base != head and git('merge-base', base, head) == base, 'Update from develop first')
    label = checks.pr_label(branch, base, head)
    text = body.read_text().strip()
    pr_metadata.validate_body(text, label)
    require(gh('api', 'user', '--jq', '.login') == pr_metadata.OWNER,
            f'Sign in as {pr_metadata.OWNER} to author this PR')
    portable(base)
    require(not git('status', '--porcelain') and git('rev-parse', 'HEAD') == head, 'Dirty checkout')
    pulls = api(f'pulls?state=open&head=AntonMazur:{branch}')
    if pulls:
        require(len(pulls) == 1 and pulls[0]['user']['login'] == pr_metadata.OWNER and
                pulls[0]['base']['ref'] == BASE and
                pulls[0]['head']['repo']['id'] == checks.REPO_ID and not pulls[0].get('auto_merge'),
                'Unexpected author, PR target or auto-merge')
        if not pulls[0]['draft']:
            gh('pr', 'ready', pulls[0]['number'], '--undo', '--repo', REPO)
    if not pulls or pulls[0]['head']['sha'] != head:
        git('push', '--no-follow-tags', 'origin', f'{head}:refs/heads/{branch}')
    if pulls:
        pr = pulls[0]
        gh('api', f"repos/{REPO}/pulls/{pr['number']}", '--method', 'PATCH',
           '-f', 'title=' + title, '-f', 'body=' + text)
    else:
        created = gh('api', f'repos/{REPO}/pulls', '--method', 'POST', '-f', 'base=' + BASE,
                     '-f', 'head=' + branch, '-F', 'draft=true', '-f', 'title=' + title,
                     '-f', 'body=' + text)
        pr = json.loads(created)
    pr_metadata.apply_metadata(pr, label, gh)
    saved = api(f"pulls/{pr['number']}")
    require(saved['state'] == 'open' and saved['draft'] and saved['head']['sha'] == head and
            saved['base']['ref'] == BASE and saved['base']['sha'] == base and
            (saved['body'] or '').replace('\r\n', '\n').strip() == text and saved['title'] == title,
            'Draft revision, target or content changed. Check the PR before continuing')
    pr_metadata.validate_saved(saved, label)
    print(saved['html_url'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('preflight')
    commands.add_parser('start').add_argument('branch')
    new = commands.add_parser('draft')
    new.add_argument('--title', required=True)
    new.add_argument('--body-file', required=True, type=Path)
    for action in ('check', 'ready'):
        cmd = commands.add_parser(action)
        cmd.add_argument('number', type=int)
        cmd.add_argument('--download-again', action='store_true', help='Also revalidate on this computer')
        if action == 'ready':
            cmd.add_argument('--reviews', required=True, type=Path)
    args = parser.parse_args()
    os.chdir(ci.ROOT)
    try:
        if args.command == 'start':
            start(args.branch)
        elif args.command == 'preflight':
            preflight()
        elif args.command == 'draft':
            draft(args.title, args.body_file)
        else:
            require(not git('status', '--porcelain'), 'Check a clean revision')
            records = None
            if args.command == 'ready':
                records = json.loads(args.reviews.read_text())
                require(isinstance(records, dict), 'Expected two review records')
            result = checks.verify(args.number, records, args.download_again)
            print(json.dumps(result, indent=2))
            if records is not None:
                gh('pr', 'ready', args.number, '--repo', REPO)
    except (ValueError, KeyError, TypeError, OSError, ET.ParseError, subprocess.CalledProcessError) as error:
        parser.error(str(error))


if __name__ == '__main__':
    main()
