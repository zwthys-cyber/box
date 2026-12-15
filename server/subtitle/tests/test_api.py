"""API contract tests; no Whisper model, ffmpeg or paid API is called."""
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch, Mock

from fastapi.testclient import TestClient

TMP = tempfile.TemporaryDirectory()
os.environ['JOBS_FILE'] = str(Path(TMP.name) / 'jobs.json')
spec = importlib.util.spec_from_file_location('orbix_subtitle_test', Path(__file__).parents[1] / 'app.py')
service = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = service
spec.loader.exec_module(service)


class SubtitleAPITests(unittest.TestCase):
    def setUp(self):
        self.auth = patch.object(service, 'ORBIX_API_KEY', 'test-key')
        self.auth.start()
        self.addCleanup(self.auth.stop)
        self.client = TestClient(service.app)
        self.headers = {'X-Api-Key': 'test-key'}

    def test_new_endpoints_require_auth_before_processing(self):
        with patch.object(service, 'transcribe_upload') as transcribe, patch.object(service.requests, 'post') as post:
            self.assertEqual(self.client.post('/api/transcribe', content=b'audio').status_code, 401)
            self.assertEqual(self.client.post('/api/translate', json={'text': 'hola'}).status_code, 401)
            transcribe.assert_not_called()
            post.assert_not_called()

    def test_translation_contract(self):
        response = Mock()
        response.json.return_value = {'choices': [{'message': {'content': '你好'}}]}
        with patch.object(service, 'DEEPSEEK_API_KEY', 'server-secret'), patch.object(service.requests, 'post', return_value=response) as post:
            result = self.client.post('/api/translate', headers=self.headers, json={'text': 'hola'})
            self.assertEqual(result.status_code, 200)
            self.assertEqual(result.json(), {'translated': '你好'})
            self.assertEqual(post.call_args.kwargs['json']['messages'][1]['content'], 'hola')

    def test_translation_reports_missing_provider_key(self):
        with patch.object(service, 'DEEPSEEK_API_KEY', ''):
            self.assertEqual(self.client.post('/api/translate', headers=self.headers, json={'text': 'hola'}).status_code, 503)

    def test_audio_stream_is_removed_after_success(self):
        paths = []
        def transcribe(path):
            paths.append(path)
            self.assertEqual(Path(path).read_bytes(), b'audio-data')
            return {'segments': [{'start': '00:00:00,000', 'end': '00:00:01,000', 'text': 'hola'}]}
        with patch.object(service, 'transcribe_upload', side_effect=transcribe):
            result = self.client.post('/api/transcribe', headers=self.headers, content=b'audio-data')
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json()['segments'][0]['text'], 'hola')
        self.assertTrue(all(not Path(path).exists() for path in paths))

    def test_audio_stream_is_removed_after_failure(self):
        paths = []
        def fail(path):
            paths.append(path)
            raise RuntimeError('recognition failed')
        with patch.object(service, 'transcribe_upload', side_effect=fail):
            with self.assertRaises(RuntimeError):
                self.client.post('/api/transcribe', headers=self.headers, content=b'audio-data')
        self.assertTrue(paths)
        self.assertTrue(all(not Path(path).exists() for path in paths))

    def test_reject_empty_and_oversized_audio(self):
        self.assertEqual(self.client.post('/api/transcribe', headers=self.headers, content=b'').status_code, 400)
        with patch.object(service, 'MAX_UPLOAD_BYTES', 2), patch.object(service, 'transcribe_upload') as transcribe:
            self.assertEqual(self.client.post('/api/transcribe', headers=self.headers, content=b'123').status_code, 413)
            transcribe.assert_not_called()

    def test_transcription_contract_formats_numeric_whisper_times(self):
        with patch.object(service, 'transcribe', return_value=[{'start': 1.25, 'end': 2.5, 'text': 'hola'}]), \
             patch.object(service, 'probe_duration', return_value=3), patch.object(service, 'release_whisper'):
            result = service.transcribe_upload('/tmp/stub-audio')
        self.assertEqual(result['segments'][0], {'start': '00:00:01,250', 'end': '00:00:02,500', 'text': 'hola'})


if __name__ == '__main__':
    unittest.main()
