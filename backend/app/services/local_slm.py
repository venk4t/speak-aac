from __future__ import annotations

import json
import re
import time
from typing import Any

import httpx

from app.config import Settings
from app.prompts import (
    AAC_SYSTEM_PROMPT,
    EMERGENCY_SAFE_FALLBACK_PHRASES,
    GENERIC_SAFE_FALLBACK_PHRASES,
    build_aac_user_prompt,
)

JSON_BLOCK_RE = re.compile(r"\{.*\}", re.DOTALL)


def normalize_phrases(raw_phrases: list[Any], *, is_emergency: bool = False) -> list[str]:
    """Guarantee exactly 8 unique, non-empty, concise AAC phrase strings."""
    cleaned: list[str] = []
    seen: set[str] = set()
    for item in raw_phrases:
        if not isinstance(item, str):
            continue
        text = " ".join(item.strip().split())
        if not text:
            continue
        key = text.lower()
        if key in seen:
            continue
        seen.add(key)
        cleaned.append(text[:120])
        if len(cleaned) == 8:
            break

    fallbacks = (
        EMERGENCY_SAFE_FALLBACK_PHRASES if is_emergency else GENERIC_SAFE_FALLBACK_PHRASES
    )
    for fb in fallbacks:
        if len(cleaned) >= 8:
            break
        if fb.lower() not in seen:
            seen.add(fb.lower())
            cleaned.append(fb)
    return cleaned[:8]


def parse_json_payload(raw_text: str) -> dict[str, Any]:
    """Safely parse raw JSON (stripping accidental code fences if present)."""
    text = raw_text.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text)
        text = re.sub(r"\s*```$", "", text)
    try:
        obj = json.loads(text)
        if isinstance(obj, dict):
            return obj
    except json.JSONDecodeError:
        pass
    match = JSON_BLOCK_RE.search(text)
    if match:
        obj = json.loads(match.group(0))
        if isinstance(obj, dict):
            return obj
    raise ValueError("Model response did not contain a valid JSON object")


class LocalSLMService:
    """Client for the fine-tuned LFM2.5 GGUF model served locally via llama-server."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    async def is_healthy(self) -> bool:
        try:
            async with httpx.AsyncClient(timeout=1.5) as client:
                resp = await client.get(f"{self.settings.llama_server_url.rstrip('/')}/health")
                return resp.status_code == 200
        except Exception:
            return False

    async def generate_phrases(
        self,
        *,
        mode: str,
        partner: str | None = None,
        prior: str | None = None,
        topic: str | None = None,
        context: str | None = None,
        temperature: float = 0.2,
    ) -> tuple[list[str], int]:
        user_prompt = build_aac_user_prompt(
            mode=mode,
            partner=partner,
            prior=prior,
            topic=topic,
            context=context,
        )
        payload = {
            "messages": [
                {"role": "system", "content": AAC_SYSTEM_PROMPT},
                {"role": "user", "content": user_prompt},
            ],
            "temperature": temperature,
            "max_tokens": 256,
        }
        url = f"{self.settings.llama_server_url.rstrip('/')}/v1/chat/completions"
        t0 = time.perf_counter()
        async with httpx.AsyncClient(timeout=25.0) as client:
            resp = await client.post(url, json=payload)
            resp.raise_for_status()
            data = resp.json()
        latency_ms = int((time.perf_counter() - t0) * 1000)

        content = data["choices"][0]["message"]["content"]
        parsed = parse_json_payload(content)
        raw_phrases = parsed.get("phrases", [])
        if not isinstance(raw_phrases, list):
            raise ValueError("Local SLM output missing 'phrases' array")

        is_emergency = (topic or "").strip().lower() == "emergency"
        phrases = normalize_phrases(raw_phrases, is_emergency=is_emergency)
        return phrases, latency_ms
