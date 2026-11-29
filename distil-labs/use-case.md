# Use Case: Speak AAC Phrase Suggester

- **Task (one sentence):** Given either a partner's transcribed speech (`Mode: respond`) or a user-selected topic icon (`Mode: initiate`), generate exactly 8 concise, natural, diverse spoken English phrases in JSON for an ALS / motor-disabled eye-tracking user to select and speak via TTS (Gradium / iOS).
- **Inputs:**
  - `Mode: respond` + `Partner: <transcribed partner utterance>` (+ optional `Prior: <previous turn>` when multi-turn)
  - `Mode: initiate` + `Topic: <topic>` (10 core topics: `Food & Drink`, `Bathroom`, `Love & Family`, `Emergency`, `Outside`, `Comfort & Pain`, `Medicine & Care`, `Feelings`, `Entertainment`, `Small Talk`, plus any free-form topic)
- **Output:** Strict JSON object `{"phrases": ["...", ..., "..."]}` containing **exactly 8** distinct, concise (1–12 words), natural first-person spoken AAC phrases. No markdown fences, no commentary.
- **Costly mistakes:**
  - Invalid JSON or wrong phrase count (must be strictly 8 bubbles for the UI layout).
  - Duplicate or near-duplicate phrases wasting precious gaze slots.
  - Robotic / AI-assistant phrasing ("How may I assist you?") instead of natural first-person human speech.
  - Missing critical opposite intents in `respond` mode (e.g., offering 8 "yes" replies and no "no" or "maybe/later" option), or offering passive responses instead of conversation starters in `initiate` mode.
  - Inappropriate or weak suggestions for urgent topics like `Emergency`, `Bathroom`, or `Comfort & Pain`.
- **Available data:** No private user data; using Google/TeamGleason SpeakFaster's **Turk Dialogues Corrected (TDC)** purely as reference material for realistic spoken AAC partner turns (`test.jsonl` + small curated seed in `train.jsonl`), with all synthetic training data generated on distil labs (`synthgen`).
- **Deployment target & hardware:** Local offline inference on iPhone (iOS app with eye-tracking + Gradium TTS / `AVSpeechSynthesizer` fallback); development/conversion laptop is Apple M4, 16 GB RAM.
- **Student models (trained in parallel):** `LFM2.5-1.2B-Instruct` (primary accuracy target, ~730 MB `Q4_K_M`) and `LFM2.5-350M` (ultra-fast fallback / comparison, ~370 MB `Q8_0`).
- **Budget:** $200.00 balance available; target spend well under $60 for tonight's run.
