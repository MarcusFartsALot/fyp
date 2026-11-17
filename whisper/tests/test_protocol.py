import threading
import time
import pytest
from fastapi.testclient import TestClient as BaseTestClient
from functools import partial
from uuid import uuid4
import jwt
from server.app import create_app
from server.config import Settings as ServerSettings
from server.engine import Prediction, Word

SECRET = 'test-only-secret-with-at-least-32-characters'
Settings = partial(ServerSettings, ticket_secret=SECRET)


def ticket(**changes):
    now = int(time.time())
    claims = dict(sub='user-1', iss='jm-transcription-session', aud='jm-whisper',
                  scope='transcribe', iat=now, exp=now + 60, jti=str(uuid4()))
    claims.update(changes)
    return jwt.encode(claims, SECRET, algorithm='HS256')


class TestClient(BaseTestClient):
    __test__ = False

    def websocket_connect(self, url, **kwargs):
        headers = kwargs.setdefault('headers', {})
        headers.setdefault('Authorization', 'Bearer ' + ticket())
        return super().websocket_connect(url, **kwargs)


START = dict(type='start', sample_rate=16000, channels=1, format='pcm_s16le', language='en')


class FakeEngine:
    def __init__(self, fail=False):
        self.model = object()
        self.error = None
        self.fail = fail
        self.calls = []
    def load(self):
        pass
    def transcribe(self, audio, language, *, final=False):
        self.calls.append((len(audio), language))
        if self.fail:
            raise RuntimeError('Simulated GPU out of memory')
        return Prediction([Word(' Hello.', 0, min(.4, len(audio) / 16000))], 'en', 12)


def finish(ws):
    events = []
    while True:
        item = ws.receive_json()
        events.append(item)
        if item['type'] in ('completed', 'error'):
            return events


def test_health_and_short_stop():
    engine = FakeEngine()
    with TestClient(create_app(Settings(), engine)) as client:
        assert client.get('/health').json()['model_available']
        with client.websocket_connect('/ws/transcribe') as ws:
            ws.send_json(START)
            assert ws.receive_json()['type'] == 'ready'
            ws.send_bytes(b'\0\0' * 8000)
            ws.send_json({'type': 'stop'})
            events = finish(ws)
            assert events[-1]['transcript'] == 'Hello.'
            assert events[-1]['duration'] == .5
            assert engine.calls == [(8000, 'en')]


@pytest.mark.parametrize('start', [{}, {**START, 'sample_rate': 48000}, {**START, 'channels': 2},
                                  {**START, 'language': 'invented'}, []])
def test_invalid_start_is_rejected(start):
    with TestClient(create_app(Settings(), FakeEngine())) as client:
        with client.websocket_connect('/ws/transcribe') as ws:
            ws.send_json(start)
            assert ws.receive_json()['type'] == 'error'


def test_empty_recording_and_retry_after_disconnect():
    with TestClient(create_app(Settings(), FakeEngine())) as client:
        with client.websocket_connect('/ws/transcribe') as ws:
            ws.send_json(START)
            assert ws.receive_json()['type'] == 'ready'
        for _ in range(100):
            if not client.get('/health').json()['busy']:
                break
            time.sleep(.01)
        with client.websocket_connect('/ws/transcribe') as ws:
            ws.send_json(START)
            assert ws.receive_json()['type'] == 'ready'
            ws.send_json({'type': 'stop'})
            assert finish(ws)[-1]['transcript'] == ''


def test_ticket_required_and_busy():
    with TestClient(create_app(Settings(), FakeEngine())) as client:
        with client.websocket_connect('/ws/transcribe', headers={'Authorization': ''}) as ws:
            assert ws.receive_json()['code'] == 'unauthorized'
        with client.websocket_connect('/ws/transcribe') as first:
            first.send_json(START)
            assert first.receive_json()['type'] == 'ready'
            with client.websocket_connect('/ws/transcribe') as second:
                assert second.receive_json()['code'] == 'busy'
            first.send_json({'type': 'stop'})
            finish(first)


def test_missing_server_secret_fails_closed():
    with TestClient(create_app(ServerSettings(), FakeEngine())) as client:
        assert not client.get('/health').json()['authentication_configured']
        with client.websocket_connect('/ws/transcribe') as ws:
            assert ws.receive_json()['code'] == 'unauthorized'



def test_inference_failure_is_explicit():
    with TestClient(create_app(Settings(), FakeEngine(fail=True))) as client:
        with client.websocket_connect('/ws/transcribe') as ws:
            ws.send_json(START)
            ws.receive_json()
            ws.send_bytes(b'\0\0' * 8000)
            ws.send_json({'type': 'stop'})
            assert finish(ws)[-1]['code'] == 'inference'


@pytest.mark.parametrize('data', [b'\0', b'\0' * 32002, b''])
def test_invalid_audio_frames(data):
    with TestClient(create_app(Settings(), FakeEngine())) as client:
        with client.websocket_connect('/ws/transcribe') as ws:
            ws.send_json(START)
            ws.receive_json()
            ws.send_bytes(data)
            assert finish(ws)[-1]['type'] == 'error'


def test_health_remains_responsive_during_inference_and_slot_is_held():
    entered, release = threading.Event(), threading.Event()
    class SlowEngine(FakeEngine):
        def transcribe(self, audio, language, *, final=False):
            entered.set()
            assert release.wait(5)
            return super().transcribe(audio, language, final=final)
    with TestClient(create_app(Settings(), SlowEngine())) as client:
        try:
            with client.websocket_connect('/ws/transcribe') as ws:
                ws.send_json(START)
                ws.receive_json()
                for _ in range(4):
                    ws.send_bytes(b'\0\0' * 16000)
                assert entered.wait(3)
                assert client.get('/health').json()['busy']
                release.set()
                ws.send_json({'type': 'stop'})
                assert finish(ws)[-1]['type'] == 'completed'
        finally:
            release.set()


def test_model_failure_health_remains_available():
    engine = FakeEngine()
    engine.model = None
    engine.error = 'Model not installed'
    with TestClient(create_app(Settings(), engine)) as client:
        assert not client.get('/health').json()['model_available']
        with client.websocket_connect('/ws/transcribe') as ws:
            assert ws.receive_json()['code'] == 'model_unavailable'


def test_slow_inference_rejects_excess_audio_instead_of_growing_ram():
    entered, release = threading.Event(), threading.Event()
    class SlowEngine(FakeEngine):
        def transcribe(self, audio, language, *, final=False):
            entered.set()
            assert release.wait(5)
            return super().transcribe(audio, language, final=final)
    with TestClient(create_app(Settings(max_queued_seconds=4), SlowEngine())) as client:
        try:
            with client.websocket_connect('/ws/transcribe') as ws:
                ws.send_json(START)
                ws.receive_json()
                ws.send_bytes(b'\0\0' * 16000)
                assert entered.wait(3)
                for _ in range(5):
                    ws.send_bytes(b'\0\0' * 16000)
                event = finish(ws)[-1]
                assert event['type'] == 'error'
                assert 'keep up' in event['message']
                release.set()
        finally:
            release.set()


def test_backlog_is_combined_without_losing_audio_and_stop_is_final():
    entered, release = threading.Event(), threading.Event()
    modes = []
    class SlowFirstEngine(FakeEngine):
        def transcribe(self, audio, language, *, final=False):
            modes.append(final)
            if len(modes) == 1:
                entered.set()
                assert release.wait(5)
            return super().transcribe(audio, language, final=final)
    engine = SlowFirstEngine()
    with TestClient(create_app(Settings(), engine)) as client:
        try:
            with client.websocket_connect('/ws/transcribe') as ws:
                ws.send_json(START)
                ws.receive_json()
                ws.send_bytes(b'\0\0' * 16000)
                assert entered.wait(3)  # First preview needs only one second.
                for _ in range(4):
                    ws.send_bytes(b'\0\0' * 16000)
                ws.send_json({'type': 'stop'})
                # A ping/health round trip gives the receiver time to enqueue.
                assert client.get('/health').json()['busy']
                release.set()
                events = finish(ws)
                assert events[-1]['type'] == 'completed'
                assert events[-1]['duration'] == 5
                assert modes[-1] is True
                assert engine.calls[-1] == (80000, 'en')
                assert all('queued_audio_seconds' in e for e in events if e['type'] == 'metrics')
        finally:
            release.set()
