"""Devices are not required to test the Python teams under a parent turn."""
import threading
from unittest import TestCase

from dev_team import run_team, validated_workers


class FixtureParent:
    def __init__(self):
        self.plan = self
        self.lock = threading.RLock()
        self.done = threading.Event()
        self.session = ('user', 1)
        self.connection = 'one'
        self.browser = None

    def check(self):
        assert not self.done.is_set()

    def current(self, session, connection):
        assert not self.done.is_set()
        assert session == self.session and connection == self.connection


def fixture():
    return validated_workers(dict(mode='build', loop=dict(team=[
        dict(role='code', task='Terminal behavior', scope=['Sources/Terminal.ada'], context=[{}]),
        dict(role='scene', task='Group objects', scope=['gate-entity'], context=[{}]),
    ])))


class TeamTests(TestCase):
    def test_runs_independent_requests_in_parallel_without_editor_tools(self):
        barrier = threading.Barrier(2)
        parent = FixtureParent()
        updates, requests = [], []

        def request(child, data, parse):
            barrier.wait(timeout=3)
            self.assertFalse(data['tools'])
            self.assertLessEqual(data['max_output_tokens'], 4096)
            return dict(files=[], operations=[])

        values = run_team(parent, fixture(), 'fixture', updates.append, lambda: requests.append(True), request)
        self.assertEqual(len(requests), 2)
        self.assertEqual({value['role'] for value in values}, {'code', 'scene'})
        self.assertEqual([update['status'] for update in updates].count('done'), 2)
        self.assertEqual(parent.children, [])

    def test_refuses_overlapping_scope_and_plan_mode(self):
        workers = fixture()
        workers[1]['scope'] = list(workers[0]['scope'])
        with self.assertRaises(ValueError):
            validated_workers(dict(mode='build', loop=dict(team=workers)))
        with self.assertRaises(ValueError):
            validated_workers(dict(mode='plan', loop=dict(team=fixture())))
