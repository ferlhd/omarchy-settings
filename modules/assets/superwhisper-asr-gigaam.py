#!/usr/bin/env python3
"""Superwhisper ASR worker override: GigaAM Multilingual v2 + Parakeet Ultra routing.

Speaks Superwhisper's asr-worker line protocol. Each request is first transcribed
by GigaAM Multilingual v2 (auto language, Vulkan via transcribe-cli), which is
strong on Russian morphology, "ё" and punctuation. If the result is clearly
English-dominant (Latin letters dominate), the same audio is re-transcribed by
Parakeet Ultra in a persistent sidecar worker, which keeps English words in
Latin script instead of Cyrillic transliterations such as "Окей"/"Вэйт".
"""
import array
import json
import math
import os
import select
import subprocess
import sys
import tempfile
import time
import wave

HOME = os.path.expanduser("~")
DATA_HOME = os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share")
MODELS_DIR = os.path.join(DATA_HOME, "superwhisper/models")
CLI = os.environ.get("SUPERWHISPER_TRANSCRIBE_CLI", os.path.join(HOME, ".local/bin/superwhisper-transcribe-cli"))
MODEL = os.environ.get("SUPERWHISPER_GIGAAM_MODEL", os.path.join(MODELS_DIR, "gigaam-multilingual-v2-e2e-rnnt-Q4_K_M.gguf"))
_ARG_BACKEND = sys.argv[2].lower() if len(sys.argv) > 2 else ""
BACKEND = _ARG_BACKEND if _ARG_BACKEND in ("cpu", "vulkan", "cuda") else os.environ.get("SUPERWHISPER_GIGAAM_BACKEND", "vulkan")

PARAKEET_WORKER = "/opt/superwhisper/bin/asr-worker"
PARAKEET_MODEL = os.environ.get("SUPERWHISPER_PARAKEET_MODEL", os.path.join(MODELS_DIR, "parakeet-ultra-Q4_K_M.gguf"))
PARAKEET_BACKEND = BACKEND if BACKEND in ("vulkan", "cpu") else "vulkan"
_parakeet = None


def emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def audio_info(path):
    try:
        with wave.open(path, "rb") as w:
            n = w.getnframes()
            rate = w.getframerate()
            width = w.getsampwidth()
            raw = w.readframes(n)
        dur = n / float(rate) if rate else 0.0
        rms = 0.0
        if width == 2 and raw:
            a = array.array("h")
            a.frombytes(raw[: len(raw) // 2 * 2])
            if a:
                rms = math.sqrt(sum(x * x for x in a) / len(a)) / 32768.0
        elif width == 4 and raw:
            a = array.array("f")
            a.frombytes(raw[: len(raw) // 4 * 4])
            if a:
                rms = math.sqrt(sum(x * x for x in a) / len(a))
        return dur, rms
    except Exception:
        return 0.0, 0.0


def run_cli(path, backend, timeout=120):
    fd, out_path = tempfile.mkstemp(prefix="sw-gigaam-", suffix=".txt")
    os.close(fd)
    try:
        cmd = [CLI, "-m", MODEL, "-q", "--backend", backend, "-l", "auto", "-o", out_path, path]
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=timeout)
        if res.returncode != 0:
            raise RuntimeError("transcribe-cli exited %d" % res.returncode)
        with open(out_path, "r", encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    finally:
        try:
            os.unlink(out_path)
        except OSError:
            pass


def transcribe_gigaam(path):
    t0 = time.monotonic()
    if BACKEND != "cpu":
        try:
            return run_cli(path, BACKEND), (time.monotonic() - t0) * 1000.0
        except Exception:
            pass  # fall back to CPU if Vulkan fails
    return run_cli(path, "cpu"), (time.monotonic() - t0) * 1000.0


def _read_json_line(stream, timeout):
    r, _, _ = select.select([stream], [], [], timeout)
    if not r:
        return None
    line = stream.readline()
    if not line:
        return None
    try:
        return json.loads(line)
    except Exception:
        return None


def _start_parakeet():
    global _parakeet
    if _parakeet is not None and _parakeet.poll() is None:
        return _parakeet
    try:
        p = subprocess.Popen(
            [PARAKEET_WORKER, PARAKEET_MODEL, PARAKEET_BACKEND],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
    except Exception:
        _parakeet = None
        return None
    # Wait for the ready line (the bundled worker prints Vulkan0 ready first).
    deadline = time.monotonic() + 30.0
    ready = False
    while time.monotonic() < deadline:
        msg = _read_json_line(p.stdout, max(0.1, deadline - time.monotonic()))
        if msg is None:
            if p.poll() is not None:
                break
            continue
        if msg.get("ready"):
            ready = True
            break
    if not ready:
        try:
            p.terminate()
        except Exception:
            pass
        _parakeet = None
        return None
    _parakeet = p
    return p


def transcribe_parakeet(req):
    global _parakeet
    p = _start_parakeet()
    if p is None:
        return None
    try:
        p.stdin.write(json.dumps(req, ensure_ascii=False) + "\n")
        p.stdin.flush()
        resp = _read_json_line(p.stdout, 60.0)
        if not resp or resp.get("error") or not resp.get("text"):
            raise RuntimeError("parakeet failed")
        return resp
    except Exception:
        try:
            _parakeet.terminate()
        except Exception:
            pass
        _parakeet = None
        return None


def _script_counts(text):
    cyr = 0
    lat = 0
    for ch in text:
        o = ord(ch)
        if 0x0400 <= o <= 0x04FF:
            cyr += 1
        elif 65 <= o <= 90 or 97 <= o <= 122:
            lat += 1
    return cyr, lat


def is_english_dominant(text):
    """Route English-dominant dictations to Parakeet Ultra.

    Cyrillic-dominant text (Russian or mixed Russian with English terms) stays on
    GigaAM, which handles Russian endings/ё best. Clearly Latin text uses Parakeet
    so English words are not written in Cyrillic ("Окей", "Вэйт", "Нот").
    """
    cyr, lat = _script_counts(text)
    return lat >= 8 and lat > cyr * 2


emit({
    "backend": "Vulkan0" if BACKEND == "vulkan" else BACKEND.upper(),
    "ready": True,
    "threads": os.cpu_count() or 6,
    "vulkan_mmvq_forced": False,
    "warm_ms": 100.0,
})

try:
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except Exception:
            continue
        rid = req.get("id", 0)
        wav = req.get("wav")
        if not wav:
            emit({"id": rid, "error": "missing wav"})
            continue
        try:
            t0 = time.monotonic()
            text, g_ms = transcribe_gigaam(wav)
            out = None
            if is_english_dominant(text):
                pr = transcribe_parakeet(req)
                if pr:
                    pr = dict(pr)
                    pr["id"] = rid
                    pr["asr_ms"] = round(g_ms + float(pr.get("asr_ms") or 0.0), 3)
                    out = pr
            if out is None:
                dur, rms = audio_info(wav)
                out = {
                    "asr_ms": round(g_ms, 3),
                    "audio_seconds": round(dur, 6),
                    "id": rid,
                    "language": req.get("language") or "auto",
                    "reused_audio_seconds": 0.0,
                    "rms": round(rms, 6),
                    "text": text,
                }
            emit(out)
        except Exception as exc:
            emit({"id": rid, "error": str(exc)})
finally:
    if _parakeet is not None:
        try:
            _parakeet.terminate()
        except Exception:
            pass
