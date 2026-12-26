"""Integration fixtures. Run in WSL with ADA_PLAYGROUND_AGENT pointing at the built host."""
import io
import json
import os
import socket
import threading
import unittest
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4

import dev_agent_loop as loop
from dev_plan_auth import PlanError

SESSION = ('creator', 'tab')
TOOL = 'editor_scene_get'


def request():
    return dict(accountID=SESSION[0], connectionID='local', operationID=str(uuid4()),
                providerID='local-chatgpt-plan', billingMode='chatgpt-plan', mode='build', model='fixture',
                loop=dict(project='game', session='main', generation=0),
                messages=[dict(role='user', content='Studio tools'), dict(role='user', content='Inspect the level')],
                tools=[dict(type='function', function=dict(name=TOOL, description='Read scene',
                                                           parameters={'type': 'object', 'properties': {}}))])


def fixture_plan():
    def current(session, connection):
        if session != SESSION or connection != 'local':
            raise PlanError('reauthorize')
    return SimpleNamespace(lock=threading.RLock(), turns=set(), current=current, operations={},
                           catalogs={'creator': {'models': [{'id': 'fixture', 'vision': True}]}},
                           runtime=os.environ.get('ADA_PLAYGROUND_AGENT'))


def response(output, text=''):
    delta = dict(type='response.output_text.delta', delta=text)
    done = dict(type='response.completed', response=dict(output=output, usage={'input_tokens': 8, 'output_tokens': 3}))
    return io.BytesIO(b''.join(b'data: ' + loop.encode(event) + b'\n' for event in [delta, done]))


def call(ident):
    return dict(type='function_call', call_id=ident, arguments='{}', name=TOOL)


class LoopTests(unittest.TestCase):
    def setUp(self):
        self.body = request()
        self.plan = fixture_plan()
        self.browser, self.client = socket.socketpair()
        self.addCleanup(self.browser.close)
        self.addCleanup(self.client.close)

    def test_missing_runtime_rejects_without_provider(self):
        self.plan.runtime = '/missing/playground-agent'
        with self.assertRaisesRegex(PlanError, 'runtime'):
            loop.run_loop(self.plan, SimpleNamespace(connection=self.browser), SESSION, self.body)
        self.assertFalse(self.plan.turns)

    def test_unmatched_callback_fails(self):
        with self.assertRaises(PlanError):
            loop.tool_result(self.plan, SESSION, self.body)

    def start(self):
        if not self.plan.runtime:
            self.skipTest('Set ADA_PLAYGROUND_AGENT to exercise Sloppy in WSL')
        return loop.RuntimeTurn(self.plan, SESSION, self.browser, self.body)

    def test_actual_tool_turn_and_usage(self):
        turn = self.start()
        events, requests = [], []

        def send(event):
            events.append(event)
            if event['type'] == 'invoke':
                result = dict(self.body, ticket=event['ticket'], callID=event['call']['id'],
                              generation=1, output='saved', failed=False,
                              images=['data:image/png;base64,YQ=='], feedback='build passed')
                for bad in [dict(result, ticket='stale'), dict(result, connectionID='other')]:
                    with self.assertRaises(PlanError):
                        loop.tool_result(self.plan, SESSION, bad)
                with self.assertRaises(PlanError):
                    loop.tool_result(self.plan, ('creator','another tab'), result)
                loop.tool_result(self.plan, SESSION, result)
                with self.assertRaises(PlanError):
                    loop.tool_result(self.plan, SESSION, result)

        def model(_, data, consume):
            requests.append(data)
            return consume(response([call('one')]) if len(requests) == 1 else response([], 'Done'))

        with turn.supervise(), patch.object(loop, 'request_model', model):
            with self.assertRaisesRegex(PlanError, 'busy'), self.start().supervise():
                self.fail('Duplicate channel was admitted')
            loop.drive(turn, self.body, True, send)
        self.assertEqual(len(requests), 2)
        self.assertEqual([e['type'] for e in events], ['text', 'usage', 'invoke', 'text', 'usage', 'complete'])
        self.assertIn('saved', str(requests[1]['input']))
        self.assertIn('build passed', str(requests[1]['input']))
        self.assertIn('input_image', str(requests[1]['input']))
        self.assertFalse(self.plan.turns)
        self.assertIsNotNone(turn.worker.returncode)

    def test_snapshot_completes_only_unstreamed_suffix(self):
        message = dict(type='message', content=[dict(type='output_text', text='Done')])
        for prefix in ('', 'Do', 'Done'):
            stream = response([message], prefix)
            text = ''.join(e['text'] for e in loop.events(stream, set()) if e['type'] == 'text')
            self.assertEqual(text, 'Done')

    def test_refresh_cannot_resume_expired_session_after_long_run(self):
        turn = self.start()
        turn.requests = 45
        checks = iter([(200, SESSION), (401, None)])
        self.plan.token = lambda *args, **kwargs: 'fixture'
        with patch('dev_plan_responses.http.client.HTTPSConnection') as connect, turn.supervise():
            client = connect.return_value
            client.getresponse.return_value.__enter__.return_value.status = 401
            with self.assertRaisesRegex(PlanError, 'reauthorize'):
                loop.drive(turn, self.body, True, lambda _: None, checks.__next__)
            self.assertEqual(client.request.call_count, 1)

    def test_disconnect_while_waiting(self):
        turn = self.start()
        with turn.supervise(), self.assertRaises(PlanError):
            turn.invoke({'id':'one'}, lambda _: self.client.close())
        self.assertIsNotNone(turn.worker.returncode)

    def test_repeated_failure_stops_before_second_invocation(self):
        turn = self.start()
        calls = []

        def model(_, data, consume):
            return consume(response([call(str(len(calls)))]))

        def send(event):
            if event['type'] == 'invoke':
                calls.append(event)
                loop.tool_result(self.plan, SESSION, dict(self.body, ticket=event['ticket'],
                                 callID=event['call']['id'], generation=0, failed=True, output='denied'))

        with turn.supervise(), patch.object(loop, 'request_model', model), self.assertRaisesRegex(PlanError, 'repeated'):
            loop.drive(turn, self.body, True, send)
        self.assertEqual(len(calls), 1)

    def test_two_turn_replay_keeps_evidence_and_reduces_input(self):
        previous = []
        sent, baseline = [], []
        def replay(number, steps):
            self.body = request()
            for name in ('editor_examples_read', 'editor_project_apply', 'editor_play_start'):
                definition = self.body['tools'][0]
                self.body['tools'].append(dict(definition, function=dict(definition['function'], name=name)))
            header, goal = self.body['messages']
            goal['content'] = 'Build laboratory' if number == 0 else 'Continue with the terminal'
            header['content'] += ' Preserve selected terminal and gate.'
            self.body['messages'] = [header, *previous, goal]
            previous.append(goal)
            turn = self.start()
            iteration = 0
            revision = self.body['loop']['generation']

            def model(_, data, consume):
                nonlocal iteration
                iteration += 1
                sent.append(len(loop.encode(data)))
                prior = dict(self.body, messages=[header, *previous])
                baseline.append(len(loop.encode(loop.payload(prior, True))))
                self.assertIn(goal['content'], str(data['input']))
                self.assertIn('Preserve selected terminal and gate', str(data['input']))
                if iteration > 4 or number:
                    self.assertIn('invalid selection', str(data['input']))
                    self.assertIn('store3d/station/control_console', str(data['input']))
                if number and iteration == steps:
                    self.assertIn('play passed', str(data['input']))
                    self.assertIn('revision 1', str(data['input']))
                if iteration == steps:
                    return consume(response([], 'Done'))
                action = call(f'{number}-{iteration}')
                action['name'] = {1: 'editor_examples_read', 2: 'editor_examples_read', 4: 'editor_project_apply',
                                  28: 'editor_project_apply', 29: 'editor_play_start'}.get(iteration, TOOL)
                action['arguments'] = json.dumps({'page': iteration})
                return consume(response([action]))

            def send(event):
                nonlocal revision
                if event['type'] != 'invoke':
                    return
                item = event['call']
                failed = iteration == 4
                output = 'invalid selection' if failed else json.dumps({'page': iteration, 'description': 'X' * 1800})
                if item['function']['name'] == 'editor_examples_read':
                    output = 'store3d/station/control_console'
                elif iteration == 28:
                    revision = 1
                    output = 'saved terminal and gate at revision 1'
                elif iteration == 29:
                    output = 'play passed'
                previous.extend([dict(role='assistant', content='', toolCalls=[item]),
                                 dict(role='tool', content=output, toolCallID=item['id'])])
                receipt = dict(self.body, ticket=event['ticket'], callID=item['id'],
                               generation=revision, output=output, failed=failed)
                if number == 1 and iteration in (12, 19, 27):
                    receipt['images'] = ['data:image/png;base64,' + 'YWFh' * 800]
                    previous.append(dict(role='user', kind='tool-images', content='Current game frames', images=receipt['images']))
                loop.tool_result(self.plan, SESSION, receipt)

            with turn.supervise(), patch.object(loop, 'request_model', model):
                loop.drive(turn, self.body, True, send)
            self.assertEqual(iteration, steps)
            previous.append(dict(role='assistant', content='Done'))
        replay(0, 26)
        replay(1, 31)
        print('Replay bytes, legacy and Sloppy:', sum(baseline), sum(sent))
        self.assertLess(sum(sent), sum(baseline))

    def test_long_turn_completes_after_45_tool_rounds(self):
        turn = self.start()
        events = []
        invoked = 0

        def send(event):
            nonlocal invoked
            events.append(event)
            if event['type'] == 'invoke':
                invoked += 1
                loop.tool_result(self.plan, SESSION, dict(self.body, ticket=event['ticket'],
                                 callID=event['call']['id'], generation=invoked, failed=False, output='ok'))

        def model(_, data, consume):
            if invoked == 45:
                return consume(response([], 'Done'))
            action = call(str(invoked))
            action['arguments'] = json.dumps({'page':invoked})
            return consume(response([action]))

        with turn.supervise(), patch.object(loop, 'request_model', model):
            loop.drive(turn, self.body, True, send)
        self.assertEqual(invoked, 45)
        self.assertEqual(turn.requests, 46)
        self.assertEqual(sum(event['inputTokens'] for event in events if event['type'] == 'usage'), 46 * 8)
        self.assertIn(dict(type='text', text='Done'), events)
        self.assertEqual(events[-1], dict(type='complete'))

    def test_expired_session_stops_before_request(self):
        turn = self.start()
        with turn.supervise(), patch.object(loop, 'request_model') as model, self.assertRaisesRegex(PlanError, 'reauthorize'):
            loop.drive(turn, self.body, True, lambda _: None, lambda: (401, None))
        model.assert_not_called()

if __name__ == '__main__':
    unittest.main()
