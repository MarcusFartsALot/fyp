from functools import lru_cache
from pathlib import Path
from threading import Lock
import os
import secrets
import time

import jwt

import torch
from fastapi import FastAPI, HTTPException, Header
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from transformers import AutoModelForSeq2SeqLM, AutoTokenizer
from .comparison_judge import ComparisonRequest, JudgeInputTooLong, evaluate

CHECKPOINT = "philschmid/bart-large-cnn-samsum"
SECRET = os.environ.get("WHISPER_TICKET_SECRET", "")
LOCAL_TOKEN = secrets.token_urlsafe(32)
used_tickets = {}
ticket_lock = Lock()
CACHE = Path(__file__).resolve().parents[1] / "models"
model_lock = Lock()
judge_lock = Lock()
app = FastAPI(title="BART notebook summarization")


@app.get("/", include_in_schema=False)
def home():
    return FileResponse(Path(__file__).with_name("index.html"))


class SummaryRequest(BaseModel):
    transcript: str = Field(min_length=1, max_length=120_000)


@lru_cache(maxsize=1)
def load_model():
    tokenizer = AutoTokenizer.from_pretrained(CHECKPOINT, cache_dir=CACHE)
    model = AutoModelForSeq2SeqLM.from_pretrained(CHECKPOINT, cache_dir=CACHE)
    return tokenizer, model.eval()


@torch.inference_mode()
def summarize(text):
    tokenizer, model = load_model()
    limit = 1024 - tokenizer.num_special_tokens_to_add(pair=False)
    tokens = tokenizer.encode(text, add_special_tokens=False, verbose=False)
    while tokens:
        summaries = []
        for offset in range(0, len(tokens), limit):
            chunk = tokens[offset:offset + limit]
            inputs = torch.tensor([tokenizer.build_inputs_with_special_tokens(chunk)])
            output = model.generate(input_ids=inputs, num_beams=4, do_sample=False,
                                    min_length=0, max_new_tokens=96)
            summaries.append(tokenizer.decode(output[0], skip_special_tokens=True).strip())
        result = " ".join(summaries).strip()
        if not result:
            break
        if len(summaries) == 1:
            return result
        tokens = tokenizer.encode(result, add_special_tokens=False, verbose=False)
    raise RuntimeError("The model produced an empty summary.")


def authorized_user(header):
    token = header.removeprefix("Bearer ")
    if token == header:
        return None
    if secrets.compare_digest(token.encode(), LOCAL_TOKEN.encode()):
        return "local"
    if len(SECRET) < 32:
        return None
    try:
        claims = jwt.decode(token, SECRET, algorithms=["HS256"], audience="jm-bart",
                            issuer="jm-transcription-session",
                            options={"require": ["exp", "iat", "jti", "sub", "scope"]})
        if claims["scope"] != "summarize" or claims["exp"] - claims["iat"] > 60:
            return None
        with ticket_lock:
            for key in [k for k, expiry in used_tickets.items() if expiry <= time.time()]:
                del used_tickets[key]
            if claims["jti"] in used_tickets:
                return None
            used_tickets[claims["jti"]] = claims["exp"]
        return claims["sub"]
    except (jwt.InvalidTokenError, TypeError, KeyError):
        return None


@app.on_event("startup")
def local_link():
    print(f"Local browser: http://127.0.0.1:{os.getenv('BART_PORT', '8001')}/#key={LOCAL_TOKEN}", flush=True)


@app.post("/summarize")
def summarize_transcript(request: SummaryRequest, authorization: str = Header(default="")):
    if not authorized_user(authorization):
        raise HTTPException(401, "A fresh summarization ticket is required.")
    text = request.transcript.strip()
    if not text:
        raise HTTPException(422, "Enter a transcript containing text.")
    if not model_lock.acquire(blocking=False):
        raise HTTPException(503, "A summary is in progress. Try again shortly.")
    try:
        return {"model": CHECKPOINT, "summary": summarize(text)}
    finally:
        model_lock.release()


@app.post("/comparison-judge")
def comparison_judge(request: ComparisonRequest, authorization: str = Header(default="")):
    if not authorized_user(authorization):
        raise HTTPException(401, "A fresh summarization ticket is required.")
    if not judge_lock.acquire(blocking=False):
        raise HTTPException(503, "The comparison judge is busy. Try again shortly.")
    try:
        return evaluate(request, CACHE)
    except JudgeInputTooLong:
        raise HTTPException(422, "Use a shorter source for the comparison.") from None
    finally:
        judge_lock.release()
