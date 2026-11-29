# Speak

**Offline, eye-gaze communication on an iPhone for people with ALS and motor disabilities.**

---

## 1. The Problem: Losing Speech Should Not Cost \$15,000

Amyotrophic Lateral Sclerosis (ALS) and severe motor disabilities remove a person's ability to speak and move their hands. The person stays fully alert, but cannot join normal conversation. The same communication barrier also affects stroke survivors with aphasia and millions of intubated hospital patients each year.

Today, Augmentative and Alternative Communication (AAC) hardware and software fail these users in four ways:

- **Extreme hardware cost:** Dedicated eye-tracking tablets (such as Tobii Dynavox systems) cost between \$10,000 and \$16,000.
- **Slow typing speed:** Patients select one letter at a time at 8 to 15 words per minute. Normal human speech runs at 150 words per minute. By the time a patient finishes a reply, the conversation moves on.
- **Cloud lock-in and privacy loss:** Cloud language models require stable internet, add recurring API costs, and send intimate medical conversations off the device.
- **Clinical design that removes dignity:** Legacy AAC apps look like outdated medical forms and speak with robotic voices.

---

## 2. Why We Picked This Track: From a 64B Cloud Paper to a 697 MB Offline iPhone

In 2024, Google Research and Team Gleason published **SpeakFaster** in *Nature Communications* (*"Using large language models to accelerate communication for eye gaze typing users with ALS"*). That paper proved that large language models can greatly increase eye-gaze communication speed.

However, the SpeakFaster system had two major limits:

1. It required a **64-billion-parameter cloud model**.
2. It still required the patient to **type the first letter of every word**.

We built **Speak** to remove both limits. Using **distil labs**, we distilled a **697 MB, 100%-offline iPhone model** (`LFM2.5-1.2B-Instruct`, `Q4_K_M`) that runs natively on Apple Silicon via `llama.xcframework`.

Speak handles approximately **80% of daily replies and topic starters with zero typing in under one second**. When a patient wants to say a unique custom sentence, Speak provides a built-in eye-gaze keyboard with autocorrect. When a patient types a custom phrase more than once, Speak promotes that phrase into a personal training set for future distillation.

---

## 3. How We Used distil labs

We treated the \$200 distil labs credit grant like a real production engineering sprint. We ran a disciplined, hypothesis-driven distillation workflow and spent **\$17.53 total**.

### Pipeline Overview

1. **Task Definition:** Strict single-turn and multi-turn AAC phrase generation. Given either a partner utterance (`Mode: respond`) or a care topic (`Mode: initiate`), the model must output raw JSON with **exactly 8 distinct, concise, natural first-person spoken phrases**.
2. **Held-Out Evaluation Set (`D1`, 118 rows):** 80 real conversational partner turns from the public AAC reference benchmark plus 38 topic-initiation traces. Zero overlap with training data.
3. **Teacher Calibration (`TE1`, `TE2`):** Evaluated `zai.glm-5.3-low-thinking` twice on `D1` to establish both the target score (**98.6%**, `0.9864` mean) and evaluation noise (**±0.68%**, `±0.0068`).
4. **Synthetic Data Generation (`D2` → `D3-clean`):**
   - Ran a 128-row smoke test (`D2-smoke`, \$0.87) to catch formatting slips before scaling.
   - Generated 1,522 training rows (`D2`, \$10.13) across all conversation modes and topics.
   - Performed error analysis on Iteration 1, found weaker performance on 2-turn conversational continuity (`79.0%`) and `Love & Family` (`75.0%`), and generated 711 targeted top-up rows (`D3`, \$4.09).
   - Built a deterministic local cleaner (`clean_d3.py`) that fixed 227 inline `Partner:` formatting errors to create `D3-clean` (**2,245 rows, 100% valid 8-phrase JSON**).
5. **Parallel Student Training & Rollback Discipline:** Trained `LFM2.5-1.2B-Instruct` and `LFM2.5-350M` in parallel. We kept Iteration 2 for `1.2B` (**+2.3% gain**), detected slight capacity regression on `350M` Iteration 2 (`82.3%` vs. `84.4%`), and rolled `350M` back to its stronger Iteration 1 checkpoint.

### Verified Distillation Results (118 Held-Out Test Rows)

| Model | Quantization & Size | Base Score | Distilled Score | Teacher Gap Closed | Valid 8-Phrase JSON | Local Latency (M4) | Training Cost |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **LFM2.5-1.2B-Instruct** *(Primary, embedded on iPhone)* | `Q4_K_M` · **697 MB** | **39.8%** | **91.6%** *(Iter 2)* | **88.0%** | **118 / 118 (100%)** | **946 ms** *(82.3 tok/s)* | \$0.58 |
| **LFM2.5-350M** *(Ultra-fast companion)* | `Q8_0` · **362 MB** (`Q4_K_M` 219 MB) | **7.3%** | **84.4%** *(Iter 1)* | **84.4%** | **118 / 118 (100%)** | **423 ms** *(175.5 tok/s)* | \$0.16 |

**Key Iteration 2 Improvements (`LFM2.5-1.2B-Instruct`):**
- Two-turn conversational continuity (`respond_2turn`): **79.0% → 83.8%**
- `Love & Family` topic quality: **75.0% → 97.5%**
- `Initiate` (no context) quality: **100.0%**
- Total distil labs spend across smoke tests, 2,245 synthetic rows, teacher evals, and 5 training runs: **\$17.53**.

---

## 4. The Product: Native iPhone App Built for Eye Gaze

Speak is a native SwiftUI iOS application designed for clarity, dignity, and low eye fatigue. We removed cramped bottom navigation bars and built a footerless, high-contrast interface with tactile cards and native **ARKit TrueDepth gaze tracking** (velocity-adaptive smoothing, 4-corner auto-calibration, and strict post-selection gaze parking).

1. **Listen:** Streams partner speech live over WebSocket using **Gradium real-time STT with Semantic VAD**. When the partner finishes a sentence, Speak stops recording automatically, generates 8 tailored replies offline via **on-device `LFM2.5-1.2B`**, and speaks the chosen reply in **Gradium's natural male voice (Garrett)**.
2. **Speak:** Displays four large daily care categories (**Pain**, **Bathroom**, **Medicine**, **Family**) plus **Type** (a Keys-only eye-gaze keyboard with native iOS `UITextChecker` autocorrect). Frequently typed phrases automatically enter the personal training candidate file (`training_candidates.jsonl`).
3. **Explore:** Gives the patient independent access to the world with **Google DeepMind `gemini-3.8-flash`** (large editorial reading layout, hands-free Up/Down gaze scroll, on-demand Read Aloud, and 3 one-gaze follow-ups) and **in-app YouTube** (4 large gaze video cards plus an inline player with hands-free Play/Pause and Next controls).
4. **Caregiver Portal (`🔒`):** Keeps the patient screen at zero login friction while locking caregiver insights behind **Vonage Verify v2 SMS 2FA**. Inside, **ClickHouse** powers a human-readable care summary: Urgent Help Alerts, Pain Check-ins, Medicine Requests, Conversation Themes, and Recent Care Activity.

---

## 5. Partner Technologies & Model Documentation

| Partner | Technology / Model | Role in Live Path |
| :--- | :--- | :--- |
| **distil labs** | Synthetic data (`synthgen`), teacher eval (`zai.glm-5.3-low-thinking`), SLM distillation | Distilled `LFM2.5-1.2B-Instruct` (39.8% → 91.6%) and `LFM2.5-350M` (7.3% → 84.4%) for 100%-offline on-device AAC replies. |
| **Gradium** | Real-time Streaming STT (Semantic VAD) & TTS (`Garrett`, `POBHtemksfWQbng0`) | Streams partner speech word-by-word over `/ws/stt`, auto-stops at natural sentence end, and voices selected phrases naturally over `/api/voice/tts` (with automatic offline Apple `SFSpeechRecognizer` STT and `AVSpeechSynthesizer` TTS fallbacks). |
| **Google DeepMind** | **`gemini-3.8-flash`** (`google-genai`) | Live core path powering **Explore → Gemini** (`/api/explore/gemini`) with structured headlines, plain reading prose, takeaways, and 3 one-gaze follow-up questions. |
| **Vonage** | **Verify API v2** (`/api/caregiver/auth/start`, `/verify`) | 4-step SMS 2FA protecting caregiver care trends and medical settings on shared wheelchair-mounted devices. |
| **ClickHouse** | **ClickHouse Cloud** (`speak_aac_events`, HTTPS `JSONEachRow`) | Real-time caregiver analytics summarizing urgent alerts, pain check-ins, medicine requests, and conversation themes. |
| **Aikido Security** | Automated SAST, SCA, Secret & Mobile Audit | Verified codebase security hygiene: zero exposed API keys, strict iOS ATS, zero SQL interpolation, zero DOM XSS. |

---

## 6. Dataset Provenance, Attribution, and Licensing Compliance

We strictly respect dataset and model licenses:

- **Reference Benchmark Attribution:** We referenced the public **Turk Dialogues** AAC corpus (Vertanen & Kristensson, *EMNLP 2011*) together with Google Research / Team Gleason's **SpeakFaster — Turk Dialogues Corrected (TDC)** correction script (`correct_turk_dialogues.py`, **MIT License**).
- **No Redistribution of Raw Corpus:** This repository contains **zero raw TDC dialogue files**. We used TDC exclusively as an external reference for realistic conversational partner turns in our held-out evaluation set (`test.jsonl`) and 12 curated seed style examples.
- **100% Synthetic Training Corpus:** All 2,245 training examples used to distill our student models were generated synthetically on **distil labs (`synthgen`)**.
- **Student Model Weights & Binaries:** Base student architectures (`LFM2.5-1.2B-Instruct` and `LFM2.5-350M`) are governed by the **Liquid AI LFM Open License v1.0**. Large local artifacts (`*.gguf`, `Frameworks/build-apple/llama.xcframework`) and runtime personal data (`backend/data/`) are excluded from version control via `.gitignore`.
- **Zero Exposed Secrets:** All API keys live strictly in backend environment variables (`.env` is gitignored and never bundled into the iOS app).

---

## 7. Quick Start

### Backend (FastAPI + Gradium + Gemini + Vonage + ClickHouse)
```bash
cd backend
cp .env.example .env
# Add GRADIUM_API_KEY, GEMINI_API_KEY, VONAGE_API_KEY, VONAGE_API_SECRET, CLICKHOUSE_*

uv sync --python 3.12
uv run pytest -v
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
```

### iOS App (Native SwiftUI + ARKit Gaze + On-Device `LFM2.5`)
1. Open `ios/SpeakAAC.xcodeproj` in Xcode.
2. Select the **SpeakAAC** target, open **Signing & Capabilities**, and choose your Apple ID under **Team**.
3. Connect an iPhone with TrueDepth camera and press **⌘R**.
