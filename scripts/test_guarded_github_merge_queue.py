from pathlib import Path
import runpy
import unittest

guard = runpy.run_path(Path(__file__).with_name('guarded-github-merge-queue.py'))
check = guard['verify']
address = guard['ADDR']


def queue(repo='sandbox'):
    return dict(repository=repo, name='Merge queue', target='branch', enforcement='active',
                conditions=[dict(ref_name=[dict(include=['refs/heads/main'], exclude=[])])],
                bypass_actors=[], rules=[dict(merge_queue=[dict(grouping_strategy='ALLGREEN', merge_method='SQUASH')])])


def effect(action, target=address, **values):
    return {'address': target, 'change': {'actions': action, **values}}


class MergeQueueGuard(unittest.TestCase):
    def test_create_and_rollback_are_scoped(self):
        check({'resource_changes': [effect(['create'], after=queue())]}, [], ['sandbox'])
        check({'resource_changes': [effect(['delete'], before=queue())]}, ['sandbox'], [])

    def test_unrelated_normal_applies_are_unaffected(self):
        check({'resource_changes': [effect(['update'], 'github_repository.repos["sandbox"]')]}, [], [])

    def test_activation_rejects_drift_replacements_bypasses_and_other_changes(self):
        item = effect(['create'], after=queue())
        invalid = [
            {},
            {'resource_changes': [effect(['delete', 'create'], after=queue())]},
            {'resource_changes': [effect(['create'], 'github_repository_ruleset.merge_queue["tools"]', after=queue())]},
            {'resource_changes': [effect(['create'], after={**queue(), 'bypass_actors': [{'actor_id': 1}]})]},
            {'resource_changes': [item, effect(['update'], 'github_branch_protection.repos["sandbox"]')]},
            {'resource_changes': [item], 'resource_drift': [effect(['update'], 'github_repository.repos["sandbox"]')]},
            {'resource_changes': [item], 'complete': False},
        ]
        for plan in invalid:
            with self.subTest(plan=plan), self.assertRaises((ValueError, KeyError)):
                check(plan, [], ['sandbox'])

    def test_refresh_observation_elsewhere_is_not_an_apply_action(self):
        plan = {'resource_changes': [effect(['create'], after=queue())],
                'resource_drift': [effect(['update'], 'github_repository.repos["tools"]')]}
        check(plan, [], ['sandbox'])
        plan['resource_changes'].append(effect(['update'], 'github_repository.repos["tools"]'))
        with self.assertRaises(ValueError):
            check(plan, [], ['sandbox'])

    def test_reviewed_retry_allows_exact_create_not_replacement(self):
        check({'resource_changes': [effect(['create'], after=queue())]}, ['sandbox'], ['sandbox'], retry=True)
        with self.assertRaises(ValueError):
            check({'resource_changes': [effect(['delete', 'create'], after=queue())]}, ['sandbox'], ['sandbox'], retry=True)
        with self.assertRaises(ValueError):
            check({'resource_changes': [effect(['create'], after=queue())]}, [], ['sandbox'], retry=True)

    def test_scripts_enrollment_only_writes_reviewed_queue(self):
        target = guard['address']('scripts')
        item = effect(['create'], target, after=queue('scripts'))
        check({'resource_changes': [item]}, ['sandbox'], ['sandbox', 'scripts'])
        check({'resource_changes': [effect(['delete'], target, before=queue('scripts'))]},
              ['sandbox', 'scripts'], ['sandbox'])
        for plan in (
            {'resource_changes': [effect(['create'], target, after=queue())]},
            {'resource_changes': [item, effect(['update'], 'github_branch_protection.repos["scripts"]')]},
            {'resource_changes': [item], 'resource_drift': [effect(['update'], address)]},
        ):
            with self.subTest(plan=plan), self.assertRaises(ValueError):
                check(plan, ['sandbox'], ['sandbox', 'scripts'])

    def test_one_enrollment_change_only(self):
        with self.assertRaisesRegex(ValueError, 'ENROLLMENT_STEP_SIZE'):
            check({'resource_changes': []}, [], ['sandbox', 'scripts'])
        with self.assertRaisesRegex(ValueError, 'ENROLLMENT_STEP_SIZE'):
            check({'resource_changes': []}, ['sandbox'], ['scripts'])

    def test_queue_drift_without_enrollment_change_is_rejected(self):
        with self.assertRaises(ValueError):
            check({'resource_changes': [effect(['update'], before=queue(), after=queue())]}, ['sandbox'], ['sandbox'])


if __name__ == '__main__':
    unittest.main()
