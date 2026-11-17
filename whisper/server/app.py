import asyncio
from contextlib import asynccontextmanager, suppress
import json
import logging

from fastapi import FastAPI, WebSocket, WebSocketDisconnect

from .auth import TicketVerifier
from .config import Settings
from .engine import WhisperEngine
from .streaming import BYTES_PER_SECOND, RollingTranscript

log = logging.getLogger('uvicorn.error')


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

    tickets = TicketVerifier(settings.ticket_secret)

    @app.get('/health')
    async def health():
        return dict(status='ok' if engine.model is not None else 'unavailable',
                    model_available=engine.model is not None, model=settings.model,
                    device=settings.device, compute_type=settings.compute_type,
                    busy=busy, error=engine.error,
                    interval_seconds=settings.interval,
                    first_preview_seconds=settings.first_preview,
                    beam_size=settings.beam_size, final_beam_size=settings.final_beam_size,
                    authentication_configured=len(settings.ticket_secret) >= 32)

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
            if not tickets.authorize(ws.headers):
                await send(dict(type='error', code='unauthorized', message='A fresh transcription session is required'))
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
                        # Catch up after inference using already received audio.
                        # Reserve room for the largest permitted frame. Nothing
                        # is dropped, and stop stays behind all preceding audio.
                        while (not queue.empty() and
                               len(state.buffer) <= (settings.window + 1) * BYTES_PER_SECOND):
                            data = queue.get_nowait()
                            if data is None:
                                break
                            queued_bytes -= len(data)
                            state.append(data)
                    if (data is None and state.buffer) or state.ready():
                        # Shield and join GPU work on cancellation: don't release
                        # the single-session slot while a CTranslate2 call runs.
                        audio = state.audio()
                        job = asyncio.create_task(asyncio.to_thread(
                            engine.transcribe, audio, language, final=data is None))
                        try:
                            prediction = await asyncio.shield(job)
                        except asyncio.CancelledError:
                            with suppress(Exception):
                                await job
                            raise
                        events = state.apply(prediction, final=data is None)
                        for event in events:
                            if event['type'] == 'metrics':
                                event['queued_audio_seconds'] = round(queued_bytes / BYTES_PER_SECOND, 3)
                            await send(event)
                        log.info('Whisper: inference=%.0fms window=%.2fs queued=%.2fs boundary_words=%d final=%s',
                                 prediction.inference_ms, len(audio) / 16000,
                                 queued_bytes / BYTES_PER_SECOND,
                                 events[-1]['boundary_committed_words'], data is None)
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
