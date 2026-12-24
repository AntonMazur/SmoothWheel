"""On the macOS runner, revalidate freshly downloaded artifacts of this PR attempt."""
import json
import os
from pathlib import Path
import sys

from cloud_checks import require, validate_evidence
from dev import git


def main():
    env = os.environ
    event = json.loads(Path(env['GITHUB_EVENT_PATH']).read_text())
    pr = event['pull_request']
    # The event's merge_commit_sha can still be pending at dispatch.
    pr['merge_commit_sha'] = env['GITHUB_SHA']
    require(git('rev-parse', 'HEAD') == pr['merge_commit_sha'] and
            git('show', '-s', '--format=%P', 'HEAD').split() == [pr['base']['sha'], pr['head']['sha']],
            'Expected the current PR test merge')
    run = dict(id=env['GITHUB_RUN_ID'], run_attempt=env['GITHUB_RUN_ATTEMPT'])
    os.chdir(sys.argv[1])
    result = validate_evidence(pr, run)
    print(json.dumps(result, indent=2))
    with open(env['GITHUB_STEP_SUMMARY'], 'a') as summary:
        print('### Revalidated downloaded evidence', file=summary)
        print('~~~json', json.dumps(result, indent=2), '~~~', sep='\n', file=summary)


if __name__ == '__main__':
    main()
