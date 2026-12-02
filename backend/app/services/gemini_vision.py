from __future__ import annotations

import asyncio
import time
from typing import Any

from google import genai
from google.genai import types

from app.config import Settings
from app.prompts import AAC_SYSTEM_PROMPT, GEMINI_VISION_PROMPT, build_aac_user_prompt
from app.services.local_slm import normalize_phrases, parse_json_payload

ALLOWED_IMAGE_MIMES = frozenset({"image/jpeg", "image/png", "image/webp"})
MAX_IMAGE_BYTES = 5 * 1024 * 1024  # 5 MB


class GeminiNotConfiguredError(RuntimeError):
    pass


class GeminiService:
    """Google DeepMind Gemini Multimodal live core path for Speak AAC."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self._client: genai.Client | None = None

    @property
    def is_configured(self) -> bool:
        return bool(self.settings.gemini_api_key.strip())

    def _get_client(self) -> genai.Client:
        if not self.is_configured:
            raise GeminiNotConfiguredError("GEMINI_API_KEY is not configured in backend .env")
        if self._client is None:
            self._client = genai.Client(api_key=self.settings.gemini_api_key)
        return self._client

    async def generate_vision_phrases(
        self,
        *,
        image_bytes: bytes,
        mime_type: str,
        partner: str | None = None,
        topic: str | None = None,
    ) -> dict[str, Any]:
        """Analyze live iPhone camera frame via Gemini Multimodal and generate 8 grounded AAC phrases."""
        if mime_type not in ALLOWED_IMAGE_MIMES:
            raise ValueError(f"Unsupported image MIME type: {mime_type}")
        if not image_bytes or len(image_bytes) > MAX_IMAGE_BYTES:
            raise ValueError("Image must be between 1 byte and 5 MB")

        client = self._get_client()
        extra_lines: list[str] = []
        if partner and partner.strip():
            extra_lines.append(f"Conversation partner just said: {partner.strip()}")
        if topic and topic.strip():
            extra_lines.append(f"Patient selected topic: {topic.strip()}")
        prompt = GEMINI_VISION_PROMPT
        if extra_lines:
            prompt = f"{GEMINI_VISION_PROMPT}\n\nAdditional live context:\n" + "\n".join(extra_lines)

        t0 = time.perf_counter()

        def _call() -> str:
            response = client.models.generate_content(
                model=self.settings.gemini_model,
                contents=[
                    prompt,
                    types.Part.from_bytes(data=image_bytes, mime_type=mime_type),
                ],
                config=types.GenerateContentConfig(
                    temperature=0.3,
                    response_mime_type="application/json",
                ),
            )
            return response.text or ""

        raw_text = await asyncio.to_thread(_call)
        latency_ms = int((time.perf_counter() - t0) * 1000)

        parsed = parse_json_payload(raw_text)
        scene_summary = str(parsed.get("scene_summary") or "Live camera context analyzed.").strip()[:240]
        raw_cues = parsed.get("detected_cues", [])
        detected_cues = [
            str(c).strip()[:60]
            for c in (raw_cues if isinstance(raw_cues, list) else [])
            if str(c).strip()
        ][:6]
        is_emergency = (topic or "").strip().lower() == "emergency"
        phrases = normalize_phrases(parsed.get("phrases", []), is_emergency=is_emergency)

        return {
            "scene_summary": scene_summary,
            "detected_cues": detected_cues,
            "phrases": phrases,
            "latency_ms": latency_ms,
            "model": self.settings.gemini_model,
        }

    async def generate_text_phrases(
        self,
        *,
        mode: str,
        partner: str | None = None,
        prior: str | None = None,
        topic: str | None = None,
        context: str | None = None,
    ) -> tuple[list[str], int]:
        """Generate 8 AAC phrases via Gemini (fallback or explicit cloud selection)."""
        client = self._get_client()
        user_prompt = build_aac_user_prompt(
            mode=mode,
            partner=partner,
            prior=prior,
            topic=topic,
            context=context,
        )
        t0 = time.perf_counter()

        def _call() -> str:
            response = client.models.generate_content(
                model=self.settings.gemini_model,
                contents=user_prompt,
                config=types.GenerateContentConfig(
                    system_instruction=AAC_SYSTEM_PROMPT,
                    temperature=0.3,
                    response_mime_type="application/json",
                ),
            )
            return response.text or ""

        raw_text = await asyncio.to_thread(_call)
        latency_ms = int((time.perf_counter() - t0) * 1000)

        parsed = parse_json_payload(raw_text)
        is_emergency = (topic or "").strip().lower() == "emergency"
        phrases = normalize_phrases(parsed.get("phrases", []), is_emergency=is_emergency)
        return phrases, latency_ms

    async def ask_explore(
        self,
        *,
        query: str,
        prior_context: str | None = None,
        grounded: bool = False,
    ) -> dict[str, Any]:
        """Answer an open-ended curiosity/knowledge query cleanly for reading & eye-gaze follow-ups."""
        client = self._get_client()
        prompt = (
            "You are a warm, articulate, editorial knowledge companion inside Speak, an eye-tracking app for an adult named Venkat.\n"
            "Answer the user's question clearly, thoughtfully, and concisely so it reads effortlessly on a phone screen.\n\n"
            "Rules:\n"
            "1. Return ONLY raw JSON with keys: \"title\", \"summary\", \"key_points\", \"follow_ups\".\n"
            "2. \"title\": crisp 3-7 word editorial headline.\n"
            "3. \"summary\": 2 to 4 clear, warm sentences in plain prose (no markdown asterisks, hashes, or bullet symbols).\n"
            "4. \"key_points\": array of 2 to 3 short scannable takeaways (6-14 words each, plain text).\n"
            "5. \"follow_ups\": array of EXACTLY 3 short, intriguing follow-up questions (3-8 words each) Venkat can select with one gaze.\n\n"
        )
        if prior_context and prior_context.strip():
            prompt += f"Previous answer context: {prior_context.strip()[:400]}\n"
        prompt += f"User question: {query.strip()}"

        t0 = time.perf_counter()

        def _call(use_search: bool) -> str:
            if use_search:
                # Live Google Search grounding so topic digests are current (JSON parsed from text).
                config = types.GenerateContentConfig(
                    temperature=0.4,
                    tools=[types.Tool(google_search=types.GoogleSearch())],
                )
            else:
                config = types.GenerateContentConfig(
                    temperature=0.4,
                    response_mime_type="application/json",
                )
            response = client.models.generate_content(
                model=self.settings.gemini_model,
                contents=prompt,
                config=config,
            )
            return response.text or ""

        parsed: dict[str, Any] | None = None
        if grounded:
            try:
                parsed = parse_json_payload(await asyncio.to_thread(_call, True))
            except Exception:
                parsed = None
        if parsed is None:
            parsed = parse_json_payload(await asyncio.to_thread(_call, False))
        latency_ms = int((time.perf_counter() - t0) * 1000)

        title = str(parsed.get("title") or query.strip()).strip()[:90]
        summary = str(parsed.get("summary") or "Here is what I found.").strip()[:900]
        raw_points = parsed.get("key_points", [])
        key_points = [
            str(item).strip()[:140]
            for item in (raw_points if isinstance(raw_points, list) else [])
            if str(item).strip()
        ][:3]
        raw_follow_ups = parsed.get("follow_ups", [])
        follow_ups = [
            str(item).strip()[:65]
            for item in (raw_follow_ups if isinstance(raw_follow_ups, list) else [])
            if str(item).strip()
        ][:3]
        while len(follow_ups) < 3:
            fallback = ["Tell me more about this", "Give a simple example", "Why does this matter?"][len(follow_ups)]
            follow_ups.append(fallback)

        return {
            "title": title,
            "summary": summary,
            "key_points": key_points,
            "follow_ups": follow_ups,
            "model": self.settings.gemini_model,
            "latency_ms": latency_ms,
        }

    async def generate_json(self, prompt: str, temperature: float = 0.7) -> dict[str, Any]:
        client = self._get_client()

        def _call() -> str:
            response = client.models.generate_content(
                model=self.settings.gemini_model,
                contents=prompt,
                config=types.GenerateContentConfig(
                    temperature=temperature,
                    response_mime_type="application/json",
                ),
            )
            return response.text or ""

        return parse_json_payload(await asyncio.to_thread(_call))
