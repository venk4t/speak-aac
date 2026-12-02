"""NVIDIA Nemotron phrase engine.

Talks to any OpenAI-compatible Nemotron endpoint, selected purely by config:

* Stock Nemotron on NVIDIA's hosted API (build.nvidia.com):
    NEMOTRON_BASE_URL=https://integrate.api.nvidia.com/v1
    NEMOTRON_API_KEY=nvapi-...
    NEMOTRON_MODEL=nvidia/nemotron-3.5-lightning-30b-a3b

* Our fine-tuned Nemotron (distil labs, trained on the same AAC dataset as the LFM):
    NEMOTRON_BASE_URL=https://inference.distillabs.ai/v1
    NEMOTRON_API_KEY=<distil inference key>
    NEMOTRON_MODEL=<unique distil endpoint name>

The system prompt is the exact task description the fine-tuned model was trained on.
"""
from __future__ import annotations

import re
import time

import httpx

from app.config import Settings
from app.prompts import AAC_SYSTEM_PROMPT, build_aac_user_prompt
from app.services.local_slm import normalize_phrases, parse_json_payload

THINK_RE = re.compile(r"<think>.*?</think>", re.DOTALL)


class NemotronNotConfiguredError(RuntimeError):
    pass


class NemotronService:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    @property
    def is_configured(self) -> bool:
        return bool(self.settings.nemotron_api_key.strip() and self.settings.nemotron_model.strip())

    @property
    def model(self) -> str:
        return self.settings.nemotron_model

    @property
    def is_fine_tuned(self) -> bool:
        return "distillabs" in self.settings.nemotron_base_url

    def _headers(self) -> dict[str, str]:
        return {
            "Authorization": f"Bearer {self.settings.nemotron_api_key.strip()}",
            "Content-Type": "application/json",
        }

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
        if not self.is_configured:
            raise NemotronNotConfiguredError("NEMOTRON_API_KEY / NEMOTRON_MODEL not set")

        user_prompt = build_aac_user_prompt(
            mode=mode, partner=partner, prior=prior, topic=topic, context=context
        )
        payload: dict = {
            "model": self.settings.nemotron_model,
            "messages": [
                {"role": "system", "content": AAC_SYSTEM_PROMPT},
                {"role": "user", "content": user_prompt},
            ],
            "temperature": temperature,
            "top_p": 0.95,
            "max_tokens": 400,
        }
        if self.settings.nemotron_disable_thinking:
            # Reasoning off: AAC suggestions must appear in about a second.
            payload["chat_template_kwargs"] = {"enable_thinking": False}

        url = f"{self.settings.nemotron_base_url.rstrip('/')}/chat/completions"
        t0 = time.perf_counter()
        async with httpx.AsyncClient(timeout=self.settings.nemotron_timeout_s) as client:
            resp = await client.post(url, json=payload, headers=self._headers())
            resp.raise_for_status()
            data = resp.json()
        latency_ms = int((time.perf_counter() - t0) * 1000)

        content = data["choices"][0]["message"].get("content") or ""
        content = THINK_RE.sub("", content).strip()
        parsed = parse_json_payload(content)
        raw_phrases = parsed.get("phrases", [])
        if not isinstance(raw_phrases, list) or not raw_phrases:
            raise ValueError("Nemotron output missing 'phrases' array")

        is_emergency = (topic or "").strip().lower() == "emergency"
        return normalize_phrases(raw_phrases, is_emergency=is_emergency), latency_ms

    async def generate_json(self, prompt: str, temperature: float = 0.7) -> dict:
        """Single-turn JSON generation (used by Explore -> Social drafts)."""
        if not self.is_configured:
            raise NemotronNotConfiguredError("NEMOTRON_API_KEY / NEMOTRON_MODEL not set")
        payload: dict = {
            "model": self.settings.nemotron_model,
            "messages": [{"role": "user", "content": prompt}],
            "temperature": temperature,
            "max_tokens": 600,
        }
        if self.settings.nemotron_disable_thinking:
            payload["chat_template_kwargs"] = {"enable_thinking": False}
        url = f"{self.settings.nemotron_base_url.rstrip('/')}/chat/completions"
        async with httpx.AsyncClient(timeout=self.settings.nemotron_timeout_s) as client:
            resp = await client.post(url, json=payload, headers=self._headers())
            resp.raise_for_status()
            content = resp.json()["choices"][0]["message"].get("content") or ""
        return parse_json_payload(THINK_RE.sub("", content).strip())

    async def explore_answer(
        self, *, query: str, prior_context: str | None = None, headlines: list[str] | None = None
    ) -> dict:
        """Explore -> Ask / Read: same JSON contract as GeminiService.ask_explore."""
        prompt = (
            "You are a warm, articulate knowledge companion inside Speak, an eye-tracking app for an adult "
            "living with ALS who loves learning about their hobbies. Answer clearly and concisely for a phone screen.\n"
            'Return ONLY raw JSON with keys "title" (3-7 word headline), "summary" (2-4 warm plain-prose sentences, '
            'no markdown), "key_points" (2-3 takeaways, 6-14 words each), "follow_ups" (EXACTLY 3 short follow-up '
            "questions, 3-8 words each).\n"
        )
        if headlines:
            prompt += (
                "Base the answer ONLY on these live news headlines from the last 7 days (ignore unrelated ones, "
                "e.g. same word but different meaning):\n- " + "\n- ".join(headlines[:8]) + "\n"
            )
        if prior_context and prior_context.strip():
            prompt += f"Previous answer context: {prior_context.strip()[:400]}\n"
        prompt += f"User question: {query.strip()}"
        t0 = time.perf_counter()
        parsed = await self.generate_json(prompt, temperature=0.4)
        latency_ms = int((time.perf_counter() - t0) * 1000)
        follow_ups = [str(x).strip()[:65] for x in (parsed.get("follow_ups") or []) if str(x).strip()][:3]
        for fb in ["Tell me more about this", "Give a simple example", "Why does this matter?"]:
            if len(follow_ups) >= 3:
                break
            follow_ups.append(fb)
        return {
            "title": str(parsed.get("title") or query).strip()[:90],
            "summary": str(parsed.get("summary") or "Here is what I found.").strip()[:900],
            "key_points": [str(x).strip()[:140] for x in (parsed.get("key_points") or []) if str(x).strip()][:3],
            "follow_ups": follow_ups,
            "model": self.model,
            "latency_ms": latency_ms,
        }
