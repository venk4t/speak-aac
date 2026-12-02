# Speak

**Offline, eye-gaze communication on an iPhone for people with ALS and severe motor disabilities.**

> **distil labs Track Submission:** The core **Listen** and **Speak** communication flow runs **100% offline on iPhone** with zero cloud APIs. An optional **Online Mode** toggle in **Settings** enables additional cloud features when internet is available.

---

## 1. The Problem: Losing Speech Should Not Cost \$15,000

Amyotrophic Lateral Sclerosis (ALS) and severe motor disabilities take away speech and hand movement. The mind stays fully alert, but the person cannot join daily conversation. This barrier also affects stroke survivors with aphasia and millions of intubated hospital patients each year.

Current Augmentative and Alternative Communication (AAC) systems fail users in four ways:

- **Extreme cost:** Dedicated eye-tracking tablets (such as Tobii Dynavox systems) cost between \$10,000 and \$16,000.
- **Slow speed:** Letter-by-letter gaze typing reaches 8 to 15 words per minute. Normal human speech runs at 150 words per minute. Conversations move on before the patient finishes one sentence.
- **Cloud lock-in:** Cloud language models require stable internet and recurring fees. They also send private medical conversations off the device.
- **Clinical design:** Legacy AAC software looks like a hospital form and speaks with a robotic voice.

---

## 2. Why We Picked This Track: From a 64B Cloud Paper to a 697 MB Offline iPhone

In 2024, Google Research and Team Gleason published **SpeakFaster** in *Nature Communications* (*"Using large language models to accelerate communication for eye gaze typing users with ALS"*). That paper proved that large language models can greatly speed up eye-gaze communication.

However, SpeakFaster still had two major limits:

1. It required a **64-billion-parameter cloud model**.
2. It still required the patient to **type the first letter of every word**.

We built **Speak** to remove both limits. Using **distil labs**, we distilled a **697 MB, 100%-offline iPhone model** (`LFM2.5-1.2B-Instruct`, `Q4_K_M`). It runs natively on Apple Silicon via `llama.xcframework`.

Speak handles approximately **80% of daily replies and topic starters with zero typing in under one second**. For unique custom sentences, Speak includes a built-in eye-gaze keyboard with autocorrect. When a patient types a custom phrase more than once, Speak promotes it to a personal training file (`training_candidates.jsonl`) for future distillation.

---

## 3. How We Used distil labs

We treated the \$200 distil labs credit grant like a real production engineering sprint. We ran a disciplined, hypothesis-driven pipeline and spent **\$17.53 total**.

### Distillation Workflow

1. **Task Scope:** Strict single-turn and multi-turn AAC phrase generation. Given a partner utterance (`Mode: respond`) or a care topic (`Mode: initiate`), the model outputs raw JSON with **exactly 8 distinct, natural first-person spoken phrases**.
2. **Held-Out Evaluation Set (`D1`, 118 rows):** 80 real conversational partner turns from the public AAC reference benchmark plus 38 topic-initiation traces. This test set has zero overlap with training data.
3. **Teacher Calibration (`TE1`, `TE2`):** We evaluated `zai.glm-5.3-low-thinking` twice on `D1`. This measured both the teacher target (**98.6%**, `0.9864` mean) and evaluation noise (**±0.68%**, `±0.0068`).
4. **Synthetic Data Generation (`D2` → `D3-clean`):**
   - We ran a 128-row smoke test (`D2-smoke`, \$0.87) to catch formatting errors before scaling.
   - We generated 1,522 training rows (`D2`, \$10.13) across all conversation modes and care topics.
   - Error analysis on Iteration 1 exposed weaker scores on 2-turn conversational continuity (`79.0%`) and `Love & Family` (`75.0%`).
   - We generated 711 targeted top-up rows (`D3`, \$4.09) to close those exact gaps.
   - We wrote a deterministic local cleaner (`clean_d3.py`) that repaired 227 inline `Partner:` line slips. The final dataset (`D3-clean`) contains **2,245 rows with 100% valid 8-phrase JSON**.
5. **Parallel Student Training and Rollback Discipline:** We trained `LFM2.5-1.2B-Instruct` and `LFM2.5-350M` in parallel. We kept Iteration 2 for `1.2B` (**+2.3% gain**). On `350M`, Iteration 2 showed slight capacity regression (`82.3%` vs. `84.4%`), so we rolled `350M` back to its stronger Iteration 1 checkpoint.

### Verified Results (118 Held-Out Test Rows)

| Model | Quantization & Size | Base Score | Distilled Score | Teacher Gap Closed | Valid 8-Phrase JSON | Local Latency (M4) | Training Cost |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **LFM2.5-1.2B-Instruct** *(Primary, on iPhone)* | `Q4_K_M` · **697 MB** | **39.8%** | **91.6%** *(Iter 2)* | **88.0%** | **118 / 118 (100%)** | **946 ms** *(82.3 tok/s)* | \$0.58 |
| **LFM2.5-350M** *(Ultra-fast companion)* | `Q8_0` · **362 MB** (`Q4_K_M` 219 MB) | **7.3%** | **84.4%** *(Iter 1)* | **84.4%** | **118 / 118 (100%)** | **423 ms** *(175.5 tok/s)* | \$0.16 |

**Key Iteration 2 Gains (`LFM2.5-1.2B-Instruct`):**
- Two-turn conversational continuity (`respond_2turn`): **79.0% → 83.8%**
- `Love & Family` topic quality: **75.0% → 97.5%**
- `Initiate` (no context) quality: **100.0%**
- Total distil labs spend across smoke tests, 2,245 synthetic rows, teacher evals, and 5 training runs: **\$17.53** of \$200.00.

---

## 4. Core Submission: 100%-Offline Eye-Gaze Communication (`Listen` & `Speak`)

Our submission for the **distil labs** track is the core **Listen** and **Speak** communication flow. It is a native SwiftUI iOS app built for clarity, dignity, and low eye fatigue. The entire core experience runs **100% offline on an iPhone** — even in Airplane Mode — with zero external API calls.

### Eye-Gaze Ergonomics (`ARKit` TrueDepth — 100% On-Device)
- **Footerless, high-contrast interface:** Removes cramped bottom tab bars and replaces them with large tactile gaze cards.
- **Hands-free 4-corner auto-calibration:** Captures portrait angular eye rays without manual buttons.
- **Velocity-adaptive smoothing:** Keeps the gaze cursor steady on cards while staying responsive during deliberate eye jumps.
- **Hard Gaze Parking:** Locks the cursor for `1.25 s` after every selection and requires a `0.34 s` deliberate dwell on a new card before waking. This stops accidental double-triggers while the user reads or rests.

### Offline Core Flows
1. **Listen (100% Offline):** Captures partner speech on-device with Apple `SFSpeechRecognizer` (`requiresOnDeviceRecognition = true`, `1.35 s` silence auto-stop). Speak immediately generates 8 tailored replies locally using our distilled **`LFM2.5-1.2B-Instruct`** (`llama.xcframework`) and speaks the selected reply aloud via Apple `AVSpeechSynthesizer`.
2. **Speak (100% Offline):** Offers four large daily care categories (**Pain**, **Bathroom**, **Medicine**, **Family**) powered by on-device **`LFM2.5-1.2B-Instruct`**, plus **Type**. **Type** opens a Keys-only eye-gaze keyboard with native iOS `UITextChecker` autocorrect and next-word predictions.

---

## 5. Optional Online Mode (Toggle in Settings)

Speak works fully offline by default. When internet is available, users or caregivers can enable **Online Mode** in **Settings** to unlock optional cloud enhancements:

- **Gradium Voice Upgrade:** Replaces on-device speech with **Gradium** real-time WebSocket STT (Semantic VAD sentence auto-stop over `/ws/stt`) and **Gradium** natural male TTS (`Garrett`, `/api/voice/tts`). If the connection drops, Speak falls back automatically to on-device `SFSpeechRecognizer` and `AVSpeechSynthesizer`.
- **Explore (`Gemini` + `YouTube`):** Gives the patient independent access to the web with **Google DeepMind `gemini-3.8-flash`** (large editorial reading card, hands-free **Scroll Up / Scroll Down** gaze buttons, on-demand **Read Aloud**, and 3 one-gaze follow-ups) and an in-app **YouTube** player (4 gaze video cards plus hands-free **Play / Pause** and **Next** controls).
- **Caregiver Portal (`🔒`):** Keeps the patient view at zero login friction while locking caregiver analytics behind **Vonage Verify v2 SMS 2FA**. Inside, **ClickHouse Cloud** displays human-readable care insights: Urgent Help Alerts, Pain Check-ins, Medicine Requests, Conversation & Care Themes, Frequently Typed Phrases, and Recent Care Activity.

### Core Offline Mode vs. Optional Online Mode

| Capability | Core Offline Mode *(Default — distil labs Track)* | Optional Online Mode *(Enabled in Settings)* |
| :--- | :--- | :--- |
| **8-Phrase Replies & Topics** | **On-device `LFM2.5-1.2B`** (`llama.xcframework`) | **On-device `LFM2.5-1.2B`** *(always local)* |
| **Partner Speech (STT)** | **Apple `SFSpeechRecognizer`** *(100% on-device, `1.35 s` silence stop)* | **Gradium** live WebSocket STT *(Semantic VAD, auto-falls back offline)* |
| **Voice Output (TTS)** | **Apple `AVSpeechSynthesizer`** *(100% on-device)* | **Gradium** natural voice (`Garrett`, *auto-falls back offline*) |
| **Eye-Gaze Keyboard** | Native iOS `UITextChecker` *(100% on-device)* | Native iOS `UITextChecker` *(always local)* |
| **Explore (`Gemini` & `YouTube`)** | Hidden while offline | **Google DeepMind `gemini-3.8-flash`** + in-app YouTube |
| **Caregiver Portal (`🔒`)** | Hidden while offline | **Vonage Verify v2** SMS 2FA + **ClickHouse Cloud** care insights |

---

## 6. Technologies Used

### Core Track Partner
| Partner | Technology / Model | Role in Core Offline Submission |
| :--- | :--- | :--- |
| **distil labs** | Synthetic data (`synthgen`), teacher eval (`zai.glm-5.3-low-thinking`), SLM distillation | Distilled `LFM2.5-1.2B-Instruct` (39.8% → 91.6%) and `LFM2.5-350M` (7.3% → 84.4%) for 100%-offline on-device AAC communication. |

### Optional Online Mode & Security Integrations
| Technology | Model / Service | Role When Online Mode Is Enabled |
| :--- | :--- | :--- |
| **Gradium** | Real-time Streaming STT (Semantic VAD) & TTS (`Garrett`, `POBHtemksfWQbng0`) | Optional live streaming transcription (`/ws/stt`) and natural voice synthesis (`/api/voice/tts`) with automatic offline fallback. |
| **Google DeepMind** | **`gemini-3.8-flash`** (`google-genai`) | Optional **Explore → Gemini** Q&A (`/api/explore/gemini`) with structured reading summaries and 3 one-gaze follow-ups. |
| **Vonage** | **Verify API v2** (`/api/caregiver/auth/start`, `/verify`) | Optional 4-step SMS 2FA protecting caregiver care insights on shared wheelchair-mounted devices. |
| **ClickHouse** | **ClickHouse Cloud** (`speak_aac_events`, HTTPS `JSONEachRow`) | Optional real-time caregiver insights summarizing urgent help alerts, pain check-ins, medicine requests, and care themes. |
| **Aikido Security** | Automated SAST, SCA, Secret & Mobile Audit | Verified codebase security hygiene: zero exposed API keys, strict iOS ATS, zero SQL interpolation, zero DOM XSS. |

---

## 7. Dataset Provenance, Attribution, and Licensing Compliance

We strictly respect dataset and model licenses:

- **Reference Benchmark Attribution:** We referenced the public **Turk Dialogues** AAC corpus (Vertanen & Kristensson, *EMNLP 2011*) together with Google Research / Team Gleason's **SpeakFaster — Turk Dialogues Corrected (TDC)** script (`correct_turk_dialogues.py`, **MIT License**).
- **No Redistribution of Raw Corpus:** This repository contains **zero raw TDC dialogue files**. We used TDC exclusively as an external reference for realistic partner utterances in our held-out evaluation set (`test.jsonl`) and 12 curated seed style examples.
- **100% Synthetic Training Corpus:** All 2,245 training examples used to distill our student models were generated synthetically on **distil labs (`synthgen`)**.
- **Student Model Weights & Binaries:** Base architectures (`LFM2.5-1.2B-Instruct` and `LFM2.5-350M`) are governed by the **Liquid AI LFM Open License v1.0**. Large local binaries (`*.gguf`, `Frameworks/build-apple/llama.xcframework`) and runtime personal logs (`backend/data/`) are excluded from Git via `.gitignore`.
- **Zero Exposed Secrets:** All optional online API keys live strictly in backend environment variables (`.env` is gitignored and never bundled into the iOS app).

---

## 8. Repository Structure

```text
speak-app/
├── backup/distil-labs-lfm2.5-finetune/ # (archived) Full distil labs distillation pipeline & reproducible artifacts
│   ├── log.md                   # Complete lineage ledger (all job IDs, scores, costs, rollback notes)
│   ├── use-case.md              # Task scope, costly mistakes, and data strategy
│   ├── IOS_INTEGRATION.md       # On-device GGUF & llama.xcframework integration guide
│   ├── datasets/
│   │   ├── root-v1/             # 12 curated seed rows, job_description.json & config.yaml
│   │   └── d3-clean/            # 2,245 synthetic training rows (train.jsonl) + 118 held-out test rows (test.jsonl)
│   ├── configs/                 # All synthgen (smoke-1, full-1, topup-2) & SLM training configs
│   ├── evaluations/             # Held-out predictions for teacher (TE1/TE2) & all 4 student runs
│   └── scripts/                 # clean_d3.py, error_analysis.py, eval_local_118.py, inspect_run.py
├── ios/                         # Core 100%-offline SwiftUI app (distil labs track)
│   ├── SpeakAAC.xcodeproj       # Native iOS 17+ Xcode project
│   └── SpeakAAC/
│       ├── Services/            # GazeTracker, OnDeviceLLMService (LFM2.5), AudioManager, APIClient
│       ├── ViewModels/          # AppViewModel
│       ├── Views/               # RootView, HomeView, ListenView, TopicsView, GazeKeyboardView, ExploreView, CaregiverSheetView
│       └── Theme/               # SpeakTheme (Warm Daylight & Quiet Charcoal)
└── backend/                     # Optional FastAPI server for Online Mode (Gradium, Gemini, Vonage, ClickHouse, YouTube)
    ├── app/
    │   ├── main.py              # REST + /ws/stt live streaming endpoints
    │   └── services/            # gradium_voice, gemini_vision, vonage_auth, clickhouse_analytics, local_slm, phrase_learner, youtube_search
    ├── scripts/start_llama.sh   # Optional local llama-server runner for desktop testing
    └── tests/test_api.py        # Pytest suite (7/7 passing)
```

---

## 9. Quick Start

### Core iOS App (100% Offline — No Backend Required)
1. Place `speak-aac-1.2b-iter2-Q4_K_M.gguf` in `ios/SpeakAAC/Models/` and `llama.xcframework` in `Frameworks/build-apple/`.
2. Open `ios/SpeakAAC.xcodeproj` in Xcode.
3. Select the **SpeakAAC** target, open **Signing & Capabilities**, and choose your Apple ID under **Team**.
4. Connect an iPhone with a TrueDepth camera and press **⌘R**.
5. Grant **Camera** (ARKit eye gaze), **Microphone**, and **Speech Recognition** permissions on first launch.

### Optional Backend (Only Needed When Enabling Online Mode in Settings)
```bash
cd backend
cp .env.example .env
# Add GRADIUM_API_KEY, GEMINI_API_KEY, VONAGE_API_KEY, VONAGE_API_SECRET, CLICKHOUSE_*

uv sync --python 3.12
uv run pytest -v
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
```
