"""Opt-in WAV replay benchmark and WER/CER scoring; writes only to --output."""
import argparse
import asyncio
import json
import math
from pathlib import Path
import re
import time
import unicodedata

import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly
from websockets.asyncio.client import connect


def normalize(text):
    text = unicodedata.normalize('NFKC', text).casefold()
    return ''.join(c for c in text if not unicodedata.category(c).startswith('P'))


def distance(reference, hypothesis):
    previous = list(range(len(hypothesis) + 1))
    for i, ref in enumerate(reference, 1):
        current = [i]
        for j, hyp in enumerate(hypothesis, 1):
            current.append(min(current[-1] + 1, previous[j] + 1, previous[j - 1] + (ref != hyp)))
        previous = current
    return previous[-1]


def score(reference, hypothesis):
    ref, hyp = normalize(reference), normalize(hypothesis)
    words, predicted = ref.split(), hyp.split()
    chars, predicted_chars = re.sub(r'\s', '', ref), re.sub(r'\s', '', hyp)
    return {'wer': distance(words, predicted) / len(words) if words else None,
            'cer': distance(chars, predicted_chars) / len(chars) if chars else None}


async def benchmark(args):
    rate, audio = wavfile.read(args.audio)
    if np.issubdtype(audio.dtype, np.integer):
        if audio.dtype == np.uint8:
            audio = (audio.astype(np.float32) - 128) / 128
        else:
            audio = audio.astype(np.float32) / (np.iinfo(audio.dtype).max + 1)
    if audio.ndim == 2:
        audio = audio.mean(axis=1)
    factor = math.gcd(rate, 16000)
    audio = resample_poly(audio, 16000 // factor, rate // factor)
    pcm = (np.clip(audio, -1, .999969) * 32768).astype('<i2').tobytes()
    headers = {'Authorization': 'Bearer ' + args.token} if args.token else {}
    async with connect(args.url, additional_headers=headers, max_size=4_000_000) as ws:
        await ws.send(json.dumps({'type': 'start', 'sample_rate': 16000, 'channels': 1,
                                  'format': 'pcm_s16le', 'language': args.language}))
        ready = json.loads(await ws.recv())
        if ready['type'] != 'ready':
            raise RuntimeError(ready)
        started = time.perf_counter()
        events = []

        async def receive():
            while True:
                event = json.loads(await ws.recv())
                event['received_seconds'] = time.perf_counter() - started
                events.append(event)
                if event['type'] == 'error':
                    raise RuntimeError(event)
                if event['type'] == 'completed':
                    return event

        receiving = asyncio.create_task(receive())
        try:
            for offset in range(0, len(pcm), 6400):
                # Send at capture speed; latency includes windowing and transport.
                await asyncio.sleep(max(0, (offset + len(pcm[offset:offset + 6400])) / 32000 - (time.perf_counter() - started)))
                await ws.send(pcm[offset:offset + 6400])
            await ws.send('{"type":"stop"}')
            completed = await asyncio.wait_for(receiving, 120)
        finally:
            if not receiving.done():
                receiving.cancel()
        reference = Path(args.reference).read_text(encoding='utf-8')
        latencies = [e['received_seconds'] - e['end'] for e in events if e['type'] == 'segment_final']
        result = dict(source=args.source, language=args.language, audio_seconds=len(pcm) / 32000,
                      transcript=completed['transcript'], **score(reference, completed['transcript']),
                      final_segment_latency_p50=float(np.median(latencies)) if latencies else None,
                      final_segment_latency_p95=float(np.percentile(latencies, 95)) if latencies else None,
                      inference_ms=[e['inference_ms'] for e in events if e['type'] == 'metrics'], events=events)
        Path(args.output).write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
        print(json.dumps({k: v for k, v in result.items() if k not in ('events', 'transcript', 'inference_ms')}))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--audio', required=True)
    parser.add_argument('--reference', required=True)
    parser.add_argument('--output', required=True)
    parser.add_argument('--source', choices=['phone', 'glasses'], required=True)
    parser.add_argument('--language', choices=['auto', 'en', 'ms', 'zh'], default='auto')
    parser.add_argument('--url', default='ws://127.0.0.1:8000/ws/transcribe')
    parser.add_argument('--token', default='')
    asyncio.run(benchmark(parser.parse_args()))
