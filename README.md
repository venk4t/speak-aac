# Speak AAC

**Eye-tracking assistive communication and exploration for people with ALS — fast, natural, private, and dignified.**

Speak turns an everyday iPhone into a hands-free communication & exploration companion using **native ARKit TrueDepth gaze tracking** with velocity-adaptive smoothing and hard gaze parking, an **on-device fine-tuned `LFM2.5-1.2B` GGUF model**, and four live partner integrations: **Gradium**, **Google DeepMind Gemini**, **Vonage Verify v2**, and **ClickHouse** — audited end-to-end with **Aikido Security**.

---

## Core Experience (3 Vertical Gaze-First Hubs)

1. **Listen** — Live word-by-word transcription of the conversation partner over WebSocket using **Gradium real-time STT with Semantic VAD auto-stop** (automatically detects natural end-of-sentence pauses without a manual stop tap), followed by 8 tailored first-person replies from our **on-device `LFM2.5-1.2B` GGUF** spoken in **Gradium’s natural male voice (Garrett)**.
2. **Speak** — 4 spacious daily care categories (**Pain**, **Bathroom**, **Medicine**, **Family**) plus **Type**: a clean Keys-only eye-gaze keyboard with native iOS `UITextChecker` autocorrect, next-word prediction, and a **Play** button that speaks via Gradium and automatically promotes frequently typed phrases into a personal training set (`training_candidates.jsonl`).
3. **Explore** — Hands-free curiosity & independence powered by **Google DeepMind `gemini-3.8-flash`** (editorial reading view with gaze Up/Down scroll, on-demand Read Aloud, and 3 one-gaze follow-ups) and **embedded in-app YouTube** (4 large gaze video cards + inline player with eye-gaze Play/Pause, Next, and Search).
4. **Caregiver Portal (`🔒`)** — Patient speech remains instant with zero login friction, while sensitive caregiver insights (**ClickHouse** care summary: Urgent Help Alerts, Pain Check-ins, Medicine Requests, Conversation Themes, and Recent Care Activity) are locked behind **Vonage Verify v2 SMS 2FA**.

---

## Architecture & Model Documentation

| Component | Model / Technology | Role in Live Core Path |
| :--- | :--- | :--- |
| **On-Device Phrase Core** | Fine-tuned `LFM2.5-1.2B-Instruct` (`Q4_K_M` GGUF via `llama.xcframework` / `llama.cpp`) | Private, offline-capable 8-phrase AAC generation for `Mode: respond` and `Mode: initiate`, benchmarked on Google/Team Gleason *Turk Dialogues Corrected*. |
| **Live Knowledge & Curiosity Core** | **Google DeepMind Gemini (`gemini-3.8-flash`)** via `google-genai` | Live core path powering **Explore → Gemini** (`/api/explore/gemini`) with structured editorial headlines, readable prose, takeaways, and 3 one-gaze follow-ups (plus optional camera scene understanding at `/api/vision/phrases`). |
| **Real-Time Voice Loop** | **Gradium** Streaming STT (Semantic VAD) + TTS (`Garrett`, `POBHtemksfWQbng0`) | Live 24 kHz PCM WebSocket transcription (`/ws/stt`) with automatic end-of-turn detection + natural spoken voice output (`/api/voice/tts`), with offline Apple `AVSpeechSynthesizer` fallback. |
| **Caregiver 2FA Lock** | **Vonage Verify API v2** (`/api/caregiver/auth/start` & `/verify`) | 4-step SMS OTP flow issuing HMAC-SHA256 expiring Bearer tokens protecting caregiver care summaries and settings. |
| **Caregiver Insights** | **ClickHouse Cloud** (`speak_aac_events`, HTTPS `JSONEachRow`) | Real-time caregiver analytics summarizing Urgent Help alerts, Pain & Medicine check-ins, and daily conversation themes. |
| **Security Audit** | **Aikido Security** | Automated SAST, SCA, secret scanning, and iOS ATS hardening across the repository. |

---

## Security & Privacy Design

- **Zero exposed API keys:** All partner credentials live exclusively in backend environment variables (`.env` is strictly gitignored and never shipped in the iOS binary).
- **iOS Transport Security:** `NSAllowsArbitraryLoads` is disabled (`NSAllowsLocalNetworking` only for local dev); live mobile traffic runs over HTTPS/WSS.
- **Safe queries & XSS protection:** ClickHouse writes use structured `JSONEachRow` with zero SQL string interpolation; web preview avoids `innerHTML` injection; backend enforces security headers (`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store` on caregiver routes).

---

## Quick Start

### Backend
```bash
cd backend
cp .env.example .env
# Set GRADIUM_API_KEY, GEMINI_API_KEY, VONAGE_API_KEY, VONAGE_API_SECRET, CLICKHOUSE_*

uv sync --python 3.12
uv run pytest -v
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
```

### iOS App
Open `ios/SpeakAAC.xcodeproj` in Xcode, select your Apple ID under **Signing & Capabilities**, connect your iPhone, and press **⌘R**.
