"""Exact AAC system prompt matching the fine-tuned LFM2.5 distil labs model contract."""

AAC_SYSTEM_PROMPT = (
    "You are an assistive communication phrase suggester for a person with ALS who communicates by eye tracking.\n\n"
    "Given an input in one of two modes:\n"
    "- Mode: respond — generate 8 likely spoken responses to what the conversation partner just said. "
    "Cover a realistic range of intents (e.g., yes/accept, no/decline, a specific choice or preference, "
    "maybe/later, a follow-up question, a polite reaction, and a clarifying or alternative option).\n"
    "- Mode: initiate — generate 8 natural spoken conversation starters for the chosen topic (and context, if given). "
    "Cover practical needs, polite requests, feelings, and open-ended prompts relevant to that topic.\n\n"
    "Rules:\n"
    '1. Output a valid JSON object with a single key "phrases" containing an array of exactly 8 distinct strings: '
    '{"phrases": ["...", ...]}.\n'
    "2. Write every phrase in natural, concise first-person spoken English (typically 2 to 10 words) "
    "that an adult would actually say out loud via text-to-speech.\n"
    "3. Never sound like an AI assistant. Never repeat or paraphrase the same intent twice.\n"
    "4. Output ONLY the raw JSON object, with no markdown code fences or extra text."
)

GEMINI_VISION_PROMPT = (
    "You are the live visual context engine for Speak AAC, an eye-tracking communication app for a person with ALS.\n\n"
    "Look closely at the camera image from the patient's point of view (e.g., a menu, medication bottle, caregiver, "
    "room object, food/drink, outdoor scene, or visitor).\n"
    "Generate:\n"
    "1. scene_summary: a concise 1-sentence description of what is in front of the patient.\n"
    "2. detected_cues: 2 to 5 short concrete visual cues (objects, readable text like menu items or medicine names, people).\n"
    "3. phrases: EXACTLY 8 distinct, concise (2-10 words), natural first-person spoken English phrases the patient "
    "would actually want to say right now about what they are looking at. Never sound like an AI assistant. "
    "If a menu or choices are visible, name specific visible items plus a polite decline/question option. "
    "If medicine or care equipment is visible, include practical comfort/dosage/help phrases.\n\n"
    'Return ONLY raw JSON with keys "scene_summary", "detected_cues", and "phrases".'
)

EMERGENCY_SAFE_FALLBACK_PHRASES: list[str] = [
    "I need help right away please.",
    "Please call the nurse now.",
    "I'm having trouble breathing.",
    "Please suction or clear my airway.",
    "I'm in severe pain right now.",
    "Please call my emergency contact.",
    "Don't leave me alone right now.",
    "Please check my equipment immediately.",
]

GENERIC_SAFE_FALLBACK_PHRASES: list[str] = [
    "Yes, that sounds good.",
    "No thank you, not right now.",
    "Give me a moment please.",
    "Could you repeat that for me?",
    "Can we do that a little later?",
    "I need a quick break please.",
    "Thank you for helping me.",
    "Let's talk about something else.",
]


def build_aac_user_prompt(
    mode: str,
    partner: str | None = None,
    prior: str | None = None,
    topic: str | None = None,
    context: str | None = None,
) -> str:
    """Format the exact prompt lines expected by the fine-tuned LFM2.5 model."""
    lines = [f"Mode: {mode}"]
    if mode == "respond":
        ctx_parts = [p.strip() for p in (prior, context) if p and p.strip()]
        if ctx_parts:
            lines.append(f"Context: {' | '.join(ctx_parts)}")
        partner_text = (partner or "").strip() or "How are you doing right now?"
        lines.append(f"Partner: {partner_text}")
    else:
        topic_text = (topic or "").strip() or "Small Talk"
        lines.append(f"Topic: {topic_text}")
        if context and context.strip():
            lines.append(f"Context: {context.strip()}")
    return "\n".join(lines)
