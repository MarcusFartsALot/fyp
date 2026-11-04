import asyncio
from contextlib import asynccontextmanager, suppress
import json
import logging
import secrets
from urllib.request import Request, urlopen

from fastapi import FastAPI, HTTPException, Request as HttpRequest, WebSocket, WebSocketDisconnect

from .config import Settings
from .engine import WhisperEngine
from .streaming import BYTES_PER_SECOND, RollingTranscript

log = logging.getLogger(__name__)


def validate_start(message):
    if not isinstance(message, dict) or message.get('type') != 'start':
        raise ValueError('Send a start message before audio')
    if (message.get('sample_rate') != 16000 or message.get('channels') != 1 or
            message.get('format') != 'pcm_s16le'):
        raise ValueError('Only 16000 Hz mono pcm_s16le is supported')
    language = message.get('language', 'auto')
    if language not in ('auto', 'en', 'ms', 'zh'):
        raise ValueError('Language must be auto, en, ms or zh')
    return language


def create_app(settings=None, engine=None):
    settings = settings or Settings.from_env()
    engine = engine or WhisperEngine(settings)
    busy = False

    @asynccontextmanager
    async def lifespan(app):
        # Startup completes even on failure so /health can explain the problem.
        await asyncio.to_thread(engine.load)
        yield

    app = FastAPI(title='J&M local Whisper', lifespan=lifespan)

    def authorized(headers):
        return not settings.token or secrets.compare_digest(
            headers.get('authorization', ''), 'Bearer ' + settings.token)

    @app.get('/health')
    async def health():
        return dict(status='ok' if engine.model is not None else 'unavailable',
                    model_available=engine.model is not None, model=settings.model,
                    device=settings.device, compute_type=settings.compute_type,
                    busy=busy, error=engine.error,
                    summary_available=bool(settings.summary_url))

    @app.post('/summarize')
    async def summarize(request: HttpRequest):
        if not authorized(request.headers):
            raise HTTPException(401, 'Invalid server token')
        if not settings.summary_url:
            raise HTTPException(503, 'Custom summarisation service is not configured')
        body = bytearray()
        async for chunk in request.stream():
            body.extend(chunk)
            if len(body) > 1_000_000:
                raise HTTPException(413, 'Transcript is too large')
        try:
            text = json.loads(body).get('text', '')
            if not isinstance(text, str) or not text.strip():
                raise ValueError()
        except (ValueError, AttributeError):
            raise HTTPException(400, 'A nonempty text field is required') from None

        def generate():
            req = Request(settings.summary_url, json.dumps({'text': text}).encode(),
                          {'Content-Type': 'application/json'}, method='POST')
            with urlopen(req, timeout=90) as response:
                result = json.loads(response.read(1_000_000))
            if not isinstance(result.get('summary'), str):
                raise ValueError('Expected summary field')
            return {'summary': result['summary']}

        try:
            return await asyncio.to_thread(generate)
        except Exception:
            raise HTTPException(502, 'Custom summarisation service failed') from None

    @app.websocket('/ws/transcribe')
    async def transcribe(ws: WebSocket):
        nonlocal busy
        await ws.accept()
        owns_slot = False
        receiver = None
        worker = None

        async def send(event):
            await asyncio.wait_for(ws.send_json(event), 15)

        try:
            if not authorized(ws.headers):
                await send(dict(type='error', code='unauthorized', message='Invalid server token'))
                return
            if engine.model is None:
                await send(dict(type='error', code='model_unavailable', message=engine.error))
                return
            if busy:
                await send(dict(type='error', code='busy', message='The computer is transcribing another session'))
                return
            busy = owns_slot = True
            raw = await asyncio.wait_for(ws.receive_text(), 15)
            if len(raw) > 4096:
                raise ValueError('Start message is too large')
            language = validate_start(json.loads(raw))
            state = RollingTranscript(settings, language)
            queue = asyncio.Queue(maxsize=512)
            queued_bytes = 0
            await send(dict(type='ready', sample_rate=16000))

            async def receive():
                nonlocal queued_bytes
                while True:
                    message = await asyncio.wait_for(ws.receive(), 300)
                    if message['type'] == 'websocket.disconnect':
                        raise WebSocketDisconnect()
                    audio = message.get('bytes')
                    if audio is not None:
                        if not audio or len(audio) > BYTES_PER_SECOND or len(audio) % 2:
                            raise ValueError('Audio frames must be 1–32000 bytes of complete PCM16 samples')
                        queued_bytes += len(audio)
                        if queued_bytes > settings.max_queued_seconds * BYTES_PER_SECOND or queue.full():
                            raise ValueError('Transcription cannot keep up. Try a smaller model and reconnect')
                        queue.put_nowait(audio)
                    else:
                        text = message.get('text') or ''
                        if len(text) > 4096:
                            raise ValueError('Control message is too large')
                        control = json.loads(text)
                        if not isinstance(control, dict):
                            raise ValueError('Invalid control message')
                        if control.get('type') == 'ping':
                            continue
                        if control.get('type') != 'stop':
                            raise ValueError('Expected binary audio or stop')
                        await queue.put(None)
                        return

            async def process():
                nonlocal queued_bytes
                while True:
                    data = await queue.get()
                    if data is not None:
                        queued_bytes -= len(data)
                        state.append(data)
                    if (data is None and state.buffer) or state.ready():
                        # Shield and join GPU work on cancellation: don't release
                        # the single-session slot while a CTranslate2 call runs.
                        job = asyncio.create_task(asyncio.to_thread(engine.transcribe, state.audio(), language))
                        try:
                            prediction = await asyncio.shield(job)
                        except asyncio.CancelledError:
                            with suppress(Exception):
                                await job
                            raise
                        for event in state.apply(prediction, final=data is None):
                            await send(event)
                    if data is None:
                        await send(dict(type='completed', duration=state.duration,
                                        transcript=state.transcript, language=state.language))
                        return

            receiver = asyncio.create_task(receive())
            worker = asyncio.create_task(process())
            done, _ = await asyncio.wait([receiver, worker], return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
            await worker
        except WebSocketDisconnect:
            pass
        except (ValueError, asyncio.TimeoutError) as error:
            with suppress(Exception):
                await send(dict(type='error', code='protocol', message=str(error) or 'Connection timed out; retry'))
        except Exception:
            log.exception('Transcription session failed (audio and transcript are not logged)')
            with suppress(Exception):
                await send(dict(type='error', code='inference', message=(
                    'Whisper inference failed. Check CUDA/cuDNN, GPU memory and the server terminal; '
                    'try a smaller model or CPU int8.')))
        finally:
            for task in (receiver, worker):
                if task is not None:
                    if not task.done():
                        task.cancel()
                    with suppress(asyncio.CancelledError, Exception):
                        await task
            if owns_slot:
                busy = False
            with suppress(Exception):
                await ws.close()

    return app


app = create_app()
