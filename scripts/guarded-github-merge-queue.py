#!/usr/bin/env python3
"""Check the exact GitHub merge-queue plan without emitting plan details."""
import json
import re
import subprocess
import sys

QUEUE_PREFIX = 'github_repository_ruleset.merge_queue['
ADDR = QUEUE_PREFIX + '"sandbox"]'
ROLLOUT_REPOSITORIES = frozenset({'sandbox', 'scripts'})

def address(repo):
    return QUEUE_PREFIX + json.dumps(repo) + ']'
QUEUE_RETRY_MARKER = '# Guarded Sandbox queue create retry: 642c0fb9fa403e5276f1c3e1a405d6e12f2a04a4'


class GuardRejected(ValueError):
    """Fixed safe reason code; never interpolate plan values."""

VAR = re.compile(r'^variable "merge_queue_repositories" \{\n(.*?)^\}', re.M | re.S)
DEFAULT = re.compile(r'^\s*default\s*=\s*(\[[^\n]*\])\s*$', re.M)

def git(*args):
    return subprocess.run(['git', *args], text=True, capture_output=True, check=True).stdout

def enrollment(revision):
    source = git('show', revision + ':github/main.tf')
    if 'merge_queue_repositories' not in source:
        source += '\n' + git('show', revision + ':github/merge-queue.tf')
    blocks = VAR.findall(source)
    if len(blocks) != 1:
        raise GuardRejected('ENROLLMENT_DECLARATION')
    values = DEFAULT.findall(blocks[0])
    if len(values) != 1:
        raise GuardRejected('ENROLLMENT_DEFAULT')
    repos = json.loads(values[0])
    if not isinstance(repos, list) or not all(isinstance(repo, str) for repo in repos):
        raise GuardRejected('ENROLLMENT_SCOPE')
    if len(set(repos)) != len(repos) or not set(repos) <= ROLLOUT_REPOSITORIES:
        raise GuardRejected('ENROLLMENT_SCOPE')
    return sorted(repos)

def effects(records):
    for record in records:
        change = record['change']
        actions = change['actions']
        if actions not in (['no-op'], ['read']):
            yield (record['address'], actions, change)

def expected_queue(value, repo):
    if not isinstance(value, dict):
        return False
    conditions = value.get('conditions') or []
    refs = conditions[0].get('ref_name', []) if len(conditions) == 1 else []
    return (
        value['repository'] == repo and value['name'] == 'Merge queue'
        and value['target'] == 'branch' and value['enforcement'] == 'active'
        and len(refs) == 1 and refs[0]['include'] == ['refs/heads/main'] and not refs[0].get('exclude')
        and not value.get('bypass_actors')
        and len(value['rules']) == 1
        and len(value['rules'][0]['merge_queue']) == 1
        and value['rules'][0]['merge_queue'][0]['grouping_strategy'] == 'ALLGREEN'
        and value['rules'][0]['merge_queue'][0]['merge_method'] == 'SQUASH'
    )

def verify(plan, before, after, retry=False):
    if retry:
        if before != ['sandbox'] or after != ['sandbox']:
            raise GuardRejected('RETRY_SCOPE')
        before = []
    if plan.get('errored') or plan.get('complete') is False:
        raise GuardRejected('PLAN_INCOMPLETE')
    changes = list(effects(plan.get('resource_changes', [])))
    drift = list(effects(plan.get('resource_drift', [])))
    if before == after:
        if any(a.startswith(QUEUE_PREFIX) for a, _, _ in changes + drift):
            raise GuardRejected('UNEXPECTED_QUEUE_CHANGE')
        return
    added = set(after) - set(before)
    removed = set(before) - set(after)
    if (added and removed) or len(added | removed) != 1:
        raise GuardRejected('ENROLLMENT_STEP_SIZE')
    repo = next(iter(added | removed))
    if repo not in ROLLOUT_REPOSITORIES:
        raise GuardRejected('ENROLLMENT_SCOPE')
    target = address(repo)
    action = ['create'] if added else ['delete']
    # Unrelated read-only refresh observations do not make provider API writes.
    protected = {target, f'github_branch_protection.repos["{repo}"]', f'github_repository.repos["{repo}"]'}
    if any((drift_address in protected or drift_address.startswith(QUEUE_PREFIX))
           for drift_address, _, _ in drift):
        raise GuardRejected('QUEUE_RELEVANT_DRIFT')
    if len(changes) != 1:
        raise GuardRejected('PLAN_WRITE_COUNT_' + str(len(changes)))
    if changes[0][0] != target:
        raise GuardRejected('PLAN_WRITE_ADDRESS')
    if changes[0][1] != action:
        raise GuardRejected('PLAN_WRITE_ACTION')
    value = changes[0][2]['after' if added else 'before']
    if not expected_queue(value, repo):
        raise GuardRejected('RULE_SETTINGS')


def is_reviewed_retry(before, after):
    return (
        QUEUE_RETRY_MARKER in git('show', after + ':github/main.tf').splitlines()
        and QUEUE_RETRY_MARKER not in git('show', before + ':github/main.tf').splitlines()
    )


if __name__ == '__main__':
    try:
        old, new = sys.argv[1:]
        if not all(re.fullmatch(r'[0-9a-f]{40}', ref) for ref in (old, new)):
            raise GuardRejected('PUSH_REVISION')
        git('merge-base', '--is-ancestor', old, new)
        verify(json.load(sys.stdin), enrollment(old), enrollment(new), retry=is_reviewed_retry(old, new))
    except (GuardRejected, json.JSONDecodeError, KeyError, TypeError, OSError, subprocess.SubprocessError, ValueError) as error:
        if isinstance(error, GuardRejected):
            code = str(error)
        elif isinstance(error, json.JSONDecodeError):
            code = 'PLAN_JSON'
        elif isinstance(error, subprocess.SubprocessError):
            code = 'HISTORY_COMPARISON'
        elif isinstance(error, (KeyError, TypeError)):
            code = 'PLAN_SHAPE'
        else:
            code = 'GUARD_INPUT'
        print('::error::GitHub apply guard rejected the plan (' + code + ').', file=sys.stderr)
        sys.exit(1)
    print('GitHub merge-queue apply guard passed.')
