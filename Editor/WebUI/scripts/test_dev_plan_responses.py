"""Exercise the platform wire format without consuming a ChatGPT allowance."""
import json
import unittest
from unittest.mock import patch

from dev_plan_auth import PlanError

TOOL = {'type': 'function', 'function': {'name': 'editor_scene_apply', 'description': 'Edit scene',
                                       'parameters': {'type': 'object', 'properties': {}}}}


class ResponseTests(unittest.TestCase):
    def test_usage_limit_before_or_during_stream(self):
        from dev_plan_auth import read_json
        from dev_plan_responses import events
        from unittest.mock import MagicMock
        error = dict(code='subscription_sharing_usage_limit_exceeded')
        response = MagicMock(status_code=429)
        response.iter_content.return_value = [json.dumps(dict(error=error)).encode()]
        with self.assertRaisesRegex(PlanError, 'limited'):
            read_json(response)
        for event in [dict(type='response.failed', response=dict(error=error)), dict(type='error', error=error)]:
            with self.assertRaisesRegex(PlanError, 'limited'):
                list(events([('data: ' + json.dumps(event)).encode()], set()))

    def test_account_catalog(self):
        import dev_plan
        self.assertTrue(hasattr(dev_plan, 'catalog'), 'Missing account catalog')
        with patch('dev_plan_responses.request_json', return_value={'models': [
                {'slug': 'hidden', 'visibility': 'hide'},
                {'slug': 'pick', 'display_name': 'Pick', 'visibility': 'list', 'input_modalities': ['image']},
                {'slug': 'pick', 'visibility': 'list'}]}):
            self.assertEqual(dev_plan.catalog('access')['models'],
                             [dict(id='pick', title='Pick', vision=True, tools=True)])

    def test_turn_and_result(self):
        from dev_plan_responses import payload, events
        item = dict(type='function_call', name='editor_scene_apply', arguments='{}', call_id='turn1')
        stream = [dict(type='response.output_text.delta', delta='Hello'),
                  dict(type='response.completed', response=dict(output=[item]))]
        result = list(events([('data: ' + json.dumps(s)).encode() for s in stream], {'editor_scene_apply'}))
        self.assertEqual([x['type'] for x in result], ['text', 'tool', 'complete'])
        messages = [dict(role='user', content='Add cube'), dict(role='assistant', content='Hello',
                    toolCalls=[result[1]['call']]), dict(role='tool', content='Done', toolCallID='turn1')]
        body = dict(model='pick', messages=messages, tools=[TOOL])
        data = payload(body, False)
        self.assertFalse(data['store'])
        self.assertTrue(data['stream'])
        self.assertEqual(data['tools'][0]['type'], 'namespace')
        self.assertEqual(data['input'][-1], dict(type='function_call_output', call_id='turn1', output='Done'))
        self.assertEqual(data['input'][-2]['name'], 'editor_scene_apply')
        with self.assertRaises(PlanError):
            list(events([], set()))
        with self.assertRaises(PlanError):
            list(events([('data: ' + json.dumps(stream[-1])).encode()], set()))
        messages[0]['images'] = ['https://untrusted.invalid/asset']
        with self.assertRaises(ValueError):
            payload(body, True)
