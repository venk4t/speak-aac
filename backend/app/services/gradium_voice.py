from __future__ import annotations

import asyncio
import time
from typing import AsyncGenerator

import gradium

from app.config import Settings

MAX_AUDIO_BYTES = 10 * 1024 * 1024  # 10 MB


class GradiumNotConfiguredError(RuntimeError):
    pass


class GradiumVoiceService:
    """Gradium real-time TTS & STT integration for Speak AAC."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self._client: gradium.client.GradiumClient | None = None

    @property
    def is_configured(self) -> bool:
        return bool(self.settings.gradium_api_key.strip())

    def _get_client(self) -> gradium.client.GradiumClient:
        if not self.is_configured:
            raise GradiumNotConfiguredError("GRADIUM_API_KEY is not configured in backend .env")
        if self._client is None:
            self._client = gradium.client.GradiumClient(api_key=self.settings.gradium_api_key)
        return self._client

    async def synthesize_wav(
        self,
        *,
        text: str,
        voice_id: str | None = None,
    ) -> tuple[bytes, int]:
        """Synthesize natural human speech as WAV bytes via Gradium TTS."""
        client = self._get_client()
        setup = {
            "model_name": self.settings.gradium_tts_model,
            "voice_id": (voice_id or self.settings.gradium_voice_id).strip(),
            "output_format": "wav",
        }
        t0 = time.perf_counter()
        if hasattr(client, "tts"):
            result = await client.tts(setup=setup, text=text)
            audio_bytes = getattr(result, "raw_data", None) or bytes(result)
        else:
            stream = await client.tts_stream(setup=setup, text=text)
            chunks: list[bytes] = []
            async for chunk in stream.iter_bytes():
                chunks.append(chunk)
            audio_bytes = b"".join(chunks)
        latency_ms = int((time.perf_counter() - t0) * 1000)
        return audio_bytes, latency_ms

    async def transcribe_audio(
        self,
        *,
        audio_bytes: bytes,
        input_format: str = "wav",
    ) -> tuple[str, int]:
        """Transcribe partner speech audio via Gradium STT."""
        if not audio_bytes or len(audio_bytes) > MAX_AUDIO_BYTES:
            raise ValueError("Audio payload must be between 1 byte and 10 MB")
        client = self._get_client()
        setup = {
            "model_name": self.settings.gradium_stt_model,
            "input_format": input_format,
            "json_config": {"language": "en"},
        }

        t0 = time.perf_counter()
        result = await client.stt(setup=setup, audio=audio_bytes)
        latency_ms = int((time.perf_counter() - t0) * 1000)
        transcript = " ".join((result.text or "").split())
        return transcript, latency_ms

    async def stream_realtime_pcm_events(
        self,
        audio_queue: "asyncio.Queue[bytes | None]",
        *,
        language: str = "en",
    ) -> AsyncGenerator[dict, None]:
        """Yield live word events + Gradium Semantic VAD end-of-turn auto-stop from 24kHz Int16 PCM."""
        client = self._get_client()
        setup = {
            "model_name": self.settings.gradium_stt_model,
            "input_format": "pcm",
            "json_config": {"language": language},
        }

        async def _chunk_gen() -> AsyncGenerator[bytes, None]:
            while True:
                chunk = await audio_queue.get()
                if chunk is None:
                    break
                if chunk:
                    yield chunk

        stream = await client.stt_stream(setup=setup, audio=_chunk_gen())
        words: list[str] = []
        last_word_ts: float | None = None
        quiet_steps = 0

        async for msg in stream._stream:
            msg_type = msg.get("type")
            if msg_type == "text":
                word = str(msg.get("text") or "").strip()
                if word:
                    words.append(word)
                    last_word_ts = time.monotonic()
                    quiet_steps = 0
                    yield {
                        "type": "partial",
                        "delta": word,
                        "text": " ".join(words),
                    }
            elif msg_type == "step" and words and last_word_ts is not None:
                vad_list = msg.get("vad") or []
                vad_1s = 0.0
                vad_2s = 0.0
                for item in vad_list:
                    if not isinstance(item, dict):
                        continue
                    horizon = float(item.get("horizon_s", 0.0))
                    prob = float(item.get("inactivity_prob", 0.0))
                    if abs(horizon - 1.0) < 0.05:
                        vad_1s = prob
                    elif abs(horizon - 2.0) < 0.05:
                        vad_2s = prob

                elapsed = time.monotonic() - last_word_ts
                ends_sentence = words[-1][-1:] in {".", "?", "!"}

                # Semantic VAD end-of-turn detection (Gradium 1s & 2s inactivity horizons + natural pause)
                semantic_done = (vad_2s >= 0.85 and vad_1s >= 0.92 and elapsed >= 0.45)
                punct_done = (ends_sentence and vad_1s >= 0.88 and elapsed >= 0.55)
                silence_done = (elapsed >= 1.55 and vad_1s >= 0.75)

                if semantic_done or punct_done or silence_done:
                    quiet_steps += 1
                    if quiet_steps >= 3:
                        yield {
                            "type": "final",
                            "text": " ".join(words).strip(),
                            "reason": "semantic_vad",
                        }
                        return
                else:
                    quiet_steps = 0
            elif msg_type == "end_of_stream":
                break

        yield {
            "type": "final",
            "text": " ".join(words).strip(),
            "reason": "eos",
        }
