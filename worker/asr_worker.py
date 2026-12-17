#!/usr/bin/env python3
"""
Persistent local MLX Qwen3-ASR worker for Canton Dictation.
Communicates over newline-delimited JSON on stdin/stdout so the native macOS
Swift app keeps the model warm in Apple Silicon unified memory for sub-second
Hong Kong Cantonese -> Traditional Chinese dictation.
"""

from __future__ import annotations

import json
import os
import re
import sys
import threading
import time
import traceback
from typing import Any, Optional

# Ensure unbuffered stdio and clean progress reporting
os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")
os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")

_stdout_lock = threading.Lock()


def emit(payload: dict[str, Any]) -> None:
    """Write a single JSON line to stdout (flush immediately)."""
    line = json.dumps(payload, ensure_ascii=False)
    with _stdout_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()


class HKTraditionalNormalizer:
    """
    Guarantees authentic Hong Kong Traditional Chinese output while preserving
    colloquial Cantonese characters that standard OpenCC s2hk over-converts
    (e.g., 喂 -> 餵, 晒 -> 曬).
    """

    # Contexts where 餵 / 曬 genuinely are the intended Traditional characters
    _FEED_CONTEXT = re.compile(r"喂(奶|食|貓|猫|狗|魚|鱼|飽|饱|藥|药|飯|饭|水|養|养|仔|bb|BB)")
    _SUN_CONTEXT = re.compile(r"(太陽|太阳|防|暴|晾|日|生|乾|干)晒|晒(太陽|太阳|乾|干|黑|傷|伤|衣|衫|被)")

    def __init__(self) -> None:
        from opencc import OpenCC
        self._cc = OpenCC("s2hk")

    def normalize(self, text: str, ensure_traditional: bool = True, auto_space_cjk_latin: bool = False) -> str:
        text = text.strip()
        if not text:
            return ""

        if ensure_traditional:
            # Protect authentic Cantonese colloquialisms before OpenCC s2hk
            # First mark genuine feed/sun contexts so OpenCC converts them to 餵/曬
            sentinel_wei = "\uE001"
            sentinel_saai = "\uE002"
            sentinel_feed = "\uE003"
            sentinel_sun = "\uE004"

            def _mark_feed(m: re.Match[str]) -> str:
                return sentinel_feed + m.group(0)[1:]

            def _mark_sun(m: re.Match[str]) -> str:
                return m.group(0).replace("晒", sentinel_sun)

            protected = self._FEED_CONTEXT.sub(_mark_feed, text)
            protected = self._SUN_CONTEXT.sub(_mark_sun, protected)
            protected = protected.replace("喂", sentinel_wei).replace("晒", sentinel_saai)

            converted = self._cc.convert(protected)

            converted = (
                converted.replace(sentinel_wei, "喂")
                .replace(sentinel_saai, "晒")
                .replace(sentinel_feed, "餵")
                .replace(sentinel_sun, "曬")
            )
            text = converted

        if auto_space_cjk_latin:
            # Add clean space between CJK ideographs and Latin/digit words
            text = re.sub(r"([\u4e00-\u9fff\u3400-\u4dbf])([A-Za-z0-9])", r"\1 \2", text)
            text = re.sub(r"([A-Za-z0-9])([\u4e00-\u9fff\u3400-\u4dbf])", r"\1 \2", text)

        # Collapse repeated spaces while keeping single spaces
        text = re.sub(r"[ \t]{2,}", " ", text).strip()
        return text


_MODEL_ID_PATTERN = re.compile(r"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$")


class ASRWorker:
    def __init__(self) -> None:
        self.session: Any = None
        self.model_id: Optional[str] = None
        self.normalizer: Optional[HKTraditionalNormalizer] = None

    def _get_normalizer(self) -> HKTraditionalNormalizer:
        if self.normalizer is None:
            self.normalizer = HKTraditionalNormalizer()
        return self.normalizer

    def load_model(self, model_id: str) -> None:
        if not _MODEL_ID_PATTERN.match(model_id):
            emit({"event": "error", "message": f"Invalid model identifier: {model_id}"})
            return

        if self.session is not None and self.model_id == model_id:
            emit({"event": "ready", "model": model_id, "cached": True})
            return

        emit({
            "event": "status",
            "state": "loading",
            "model": model_id,
            "message": f"Loading {model_id} on Apple Silicon MLX...",
        })

        t0 = time.perf_counter()
        # Import lazily so the worker can report startup status immediately
        import mlx.core as mx
        from mlx_qwen3_asr import Session

        # Unload previous model to free unified memory
        if self.session is not None:
            self.session = None
            mx.clear_cache()

        # Redirect any stdout prints inside dependencies to stderr so stdout stays pure JSON
        saved_stdout = sys.stdout
        sys.stdout = sys.stderr
        try:
            self.session = Session(model=model_id)
            self.model_id = model_id
        finally:
            sys.stdout = saved_stdout

        elapsed = round(time.perf_counter() - t0, 2)
        emit({
            "event": "ready",
            "model": model_id,
            "load_seconds": elapsed,
        })

    def transcribe(
        self,
        req_id: str,
        audio_path: str,
        language: Optional[str] = "Cantonese",
        context: str = "",
        ensure_traditional: bool = True,
        auto_space_cjk_latin: bool = False,
    ) -> None:
        if self.session is None:
            emit({
                "event": "error",
                "id": req_id,
                "message": "Model is not loaded yet.",
            })
            return

        if not audio_path or not os.path.isfile(audio_path):
            emit({
                "event": "error",
                "id": req_id,
                "message": f"Audio file not found: {audio_path}",
            })
            return

        t0 = time.perf_counter()
        saved_stdout = sys.stdout
        sys.stdout = sys.stderr
        try:
            lang_arg = language if language and language.lower() != "auto" else None
            result = self.session.transcribe(
                audio_path,
                language=lang_arg,
                context=context or "",
            )
        finally:
            sys.stdout = saved_stdout

        raw_text = (result.text or "").strip()
        final_text = self._get_normalizer().normalize(
            raw_text,
            ensure_traditional=ensure_traditional,
            auto_space_cjk_latin=auto_space_cjk_latin,
        )
        elapsed = round(time.perf_counter() - t0, 3)

        emit({
            "event": "result",
            "id": req_id,
            "text": final_text,
            "raw_text": raw_text,
            "language": getattr(result, "language", language or "Cantonese"),
            "duration_seconds": elapsed,
        })


def main() -> None:
    worker = ASRWorker()
    emit({"event": "started", "pid": os.getpid()})

    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        try:
            cmd = json.loads(line)
        except json.JSONDecodeError as exc:
            emit({"event": "error", "message": f"Invalid JSON command: {exc}"})
            continue

        action = cmd.get("cmd")
        req_id = str(cmd.get("id", ""))
        try:
            if action == "load":
                model_id = cmd.get("model") or "koelony/Qwen3-ASR-0.6B-Cantonese-HK"
                worker.load_model(model_id)
            elif action == "transcribe":
                worker.transcribe(
                    req_id=req_id,
                    audio_path=cmd.get("audio_path", ""),
                    language=cmd.get("language", "Cantonese"),
                    context=cmd.get("context", ""),
                    ensure_traditional=bool(cmd.get("ensure_traditional", True)),
                    auto_space_cjk_latin=bool(cmd.get("auto_space_cjk_latin", False)),
                )
            elif action == "ping":
                emit({"event": "pong", "id": req_id, "model": worker.model_id})
            elif action == "quit":
                emit({"event": "bye"})
                break
            else:
                emit({"event": "error", "id": req_id, "message": f"Unknown command: {action}"})
        except Exception as exc:
            tb = traceback.format_exc()
            sys.stderr.write(tb + "\n")
            sys.stderr.flush()
            emit({
                "event": "error",
                "id": req_id,
                "message": str(exc),
            })


if __name__ == "__main__":
    main()
