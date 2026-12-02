# Speak

**An eye-controlled communication lifeline for people with ALS, on a regular iPhone. NVIDIA Nemotron predicts what they want to say, and they say it with one look.**

> **This is our submission for Accel's AI Innovate Berlin Hackathon** (team: Lena & Venkat).
> AI partner: **NVIDIA Nemotron via Nebius Token Factory**.

---

## Live product link, any hosted URL

**[PLACEHOLDER: live demo link, to be added]**

Speak is a native iOS app (eye tracking needs the iPhone's TrueDepth camera). The demo link runs the app in a hosted iPhone simulator in your browser. The simulator has no eye tracking, so tap the cards instead of looking at them.

---

## What did you build, and what problem does it solve?

**The problem.** ALS takes away speech and hand movement while the mind stays intact. About 30,000 people live with ALS in the US alone, and most lose their speech.
- Eye-tracking communication devices cost **$10,000–$16,000**.
- Gaze typing reaches **8–15 words per minute**, while normal speech runs at about 150. Conversations move on before the patient finishes a sentence.
- Newly diagnosed patients lose more than speech: their hobbies, their social life and their voice go with it.

**What we built.** Speak turns an iPhone into an eye-gaze communication device for recently diagnosed patients. The patient looks at a large card to select it, and Speak says the phrase out loud.

| Feature | What it does |
|---|---|
| **Reply** | The partner speaks. Apple on-device speech recognition transcribes it. **Nemotron** returns 8 reply options covering different intents (yes, no, a choice, later, a question…) in under a second. The patient looks at one and it is spoken aloud. |
| **Speak** | Large topic cards (Pain, Bathroom, Medicine, Family, Feelings…), each giving 8 Nemotron-generated conversation starters. An eye-gaze keyboard with autocorrect and next-word prediction handles anything custom. **Help** is always one look away and opens Emergency phrases ("I can't breathe", "Call the nurse now"). |
| **Explore** | One "Ask or search anything" bar. **Nemotron decides with tool calling** which of four tools serves the request: **ChatGPT** (questions), **YouTube** (videos), **News** (live headlines summarised by Nemotron) or **Music** (song previews). The patient stays connected to their interests, not just their care needs. |
| **Voice** | Natural **Gradium** voice for spoken output, with Apple voice / **Apple Personal Voice** (the patient's own recorded voice) as on-device fallback. |
| **Hands-free control** | ARKit TrueDepth eye tracking, hands-free 4-corner calibration, steadied gaze cursor, dwell-to-select with a 1.25 s pause after each selection. |

**The result:** one look sends a whole sentence, instead of 30–60 gaze keystrokes, on a phone the patient already owns.

---

## Models and Token Factory use

All Nemotron calls go through **Nebius Token Factory** (OpenAI-compatible API, `https://api.tokenfactory.nebius.com/v1`), from our FastAPI backend.

| Model (Nebius Token Factory) | Where it is used | How |
|---|---|---|
| **`nvidia/Nemotron-3_5-Lightning`** | **Reply & Speak phrase engine** (`/api/phrases`) | AAC system prompt → strict JSON with exactly 8 first-person phrases. Reasoning off (`chat_template_kwargs: {"enable_thinking": false}`), temperature 0.2. The backend repairs or tops up any reply to exactly 8 phrases. |
| **`nvidia/Nemotron-3_5-Lightning`** | **Explore agent: tool calling** (`/api/explore/agent`) | 4 tools (`ask_chatgpt`, `search_youtube`, `search_news`, `search_music`), `tool_choice: "required"`, temperature 0. Nemotron picks the tool and writes a short search argument, e.g. "play some Beatles" → `search_music("Beatles")`. The app shows "Nemotron picked Music · 1.2 s". |
| **`nvidia/Nemotron-3_5-Lightning`** | **Explore → News** (`/api/explore/news`) | Summarises live Google News headlines from the last 7 days into a reading card (title, summary, key points, follow-ups), grounded only on those headlines. Also the fallback answer engine for Ask. |
| **`nvidia/Nemotron-3-Ultra-550b-a55b`** | **Evaluation judge** | Scores every model on our 118 held-out AAC test rows with the original rubric (see next section). |
| **NVIDIA Nemotron 3.5 Bolt E4B** (open weights) | **Fine-tuning experiment** (archived in `backup/nemotron-bolt-e4b-lora/`) | LoRA fine-tune on our 2,245-row AAC dataset, trained locally with MLX on an Apple M4. Scored by the Ultra judge via Token Factory. |

Configuration (backend `.env`): `NEMOTRON_BASE_URL`, `NEMOTRON_MODEL=nvidia/Nemotron-3_5-Lightning`, `NEMOTRON_API_KEY`.
Other services: **OpenAI** `gpt-4.1-mini` for the ChatGPT tab, **Gradium** for spoken output, iTunes Search API (music previews), Google News RSS (headlines).

---

## Measurable model advantage

**1. Phrase quality and speed: 118 held-out AAC test rows, same judge for all (Nemotron 3 Ultra on Nebius).**

| Model | Valid 8-phrase JSON | Judge score | Avg latency |
|---|---|---|---|
| **Nemotron 3.5 Lightning, Nebius (deployed)** | 113/118 (95.8%)* | **0.615** | **636 ms** |
| Nemotron 3.5 Bolt E4B + our LoRA, local M4 | **118/118 (100%)** | 0.602 | 3,205 ms |
| LFM2.5-1.2B fine-tune (our previous on-device model) | 118/118 (100%) | 0.493 | 946 ms |

- Switching to Nemotron Lightning raised phrase quality by **+25% (0.493 → 0.615)** over our previous fine-tuned model, at about **0.6 s** per set of 8 phrases.
- The iPhone app shrank from a 697 MB on-device model to **no model on the device**, so it runs on any recent iPhone.
- \* The backend repairs or tops up every reply to exactly 8 phrases, so users never see an invalid reply.
- Caveat: the judge is also a Nemotron model, and the Ultra rubric is much harsher than the judge used in earlier runs. Raw predictions and scores: `backup/nemotron-bolt-e4b-lora/results/`.

**2. Explore routing.** Nemotron tool calling chose the right tool in every request we tested ("play some Beatles" → Music, "how did Bayern do last night" → News, "funny cat videos" → YouTube, "why is the sky blue" → ChatGPT). Each decision took about **0.9–1.2 s** on the backend and about 1–2 s end to end on the phone. This is a spot check, not a benchmark.

**3. For the patient.** One look sends a full sentence. Typing the same sentence by gaze takes 30–60 selections at 8–15 words per minute.

---

## Responsible design

- **A communication aid, not a medical device.** Speak makes no diagnostic or treatment claims.
- **Never an empty screen.** If Nemotron or the internet is unavailable, built-in safety phrases appear within seconds. **Help / Emergency phrases are always one look away** and work offline.
- **Accessible by design.** At most 4 large choices per screen. One look = one action. A 1.25 s pause after each selection prevents accidental double-selects and reduces eye fatigue.
- **Dignity and identity.** Phrases are first-person and natural, not clinical. The voice can be the patient's own (Apple Personal Voice) or a natural Gradium voice instead of a robotic one.
- **Privacy.**
  - Partner speech is transcribed **on the iPhone**; no audio leaves the device for recognition.
  - Only the transcript text goes to Nemotron. Explore queries go to the chosen tool, and the phrase being spoken goes to Gradium.
  - We removed analytics and caregiver tracking from this build, so the backend stores no conversations.
  - API keys stay on the backend and are never bundled in the app.
- **Fallbacks for every AI step.** Gradium falls back to the Apple voice. ChatGPT falls back to Nemotron. A failed tool route falls back to Ask.

---

## Pitch Slides (Read description)

**[PLACEHOLDER: slides link]**. The deck file is `docs/Speak-pitch.pptx` (5 slides, designed in the app's look).

1. **Speak:** "The mind stays. The voice goes." An eye-controlled communication lifeline on an iPhone.
2. **Problem:** ALS takes speech while the mind stays intact. Devices cost $10–16k, and gaze typing reaches 8–15 words per minute.
3. **Product:** Reply, Speak and Explore (ChatGPT · YouTube · News · Music), all controlled by eye gaze.
4. **Tech:** Nemotron on Nebius Token Factory (phrases + tool calling + news), with benchmarks.
5. **Business:** an iPhone instead of a $10–16k device; subscription model; go-to-market through ALS clinics and associations.

---

## NVIDIA Nemotron bounty

Nemotron is the core of Speak, not an add-on:
- **Brain of the conversation:** every Reply and Speak suggestion is generated by **Nemotron 3.5 Lightning** on Nebius Token Factory, in about 0.6 s, with reasoning switched off for speed.
- **Agent:** Nemotron **tool calling** routes every Explore request to ChatGPT, YouTube, News or Music. It also writes the search query and grounds News summaries in live headlines.
- **Evaluation:** **Nemotron 3 Ultra (550B)** is our judge for all models on 118 held-out AAC rows.
- **Customisation:** we fine-tuned **Nemotron 3.5 Bolt E4B** (LoRA, MLX on an M4) on our 2,245-row AAC dataset. It reached 100% valid output and a 0.602 judge score. Next step: host it on Nebius for more personal replies.

---

## How it works

```
iPhone (SwiftUI)                       Backend (FastAPI)                     Nebius Token Factory
 ─ ARKit eye gaze             HTTPS     ─ /api/phrases          ─────────▶   NVIDIA Nemotron 3.5 Lightning
 ─ Apple on-device speech   ────────▶   ─ /api/explore/agent    (tools)      (phrases, tool calling, news)
   recognition                          ─ /api/explore/news     ─ Google News RSS
 ─ Gradium / Personal Voice             ─ /api/explore/music    ─ iTunes Search
                                        ─ /api/explore/gemini   ─ OpenAI (ChatGPT tab)
                                        ─ /api/explore/youtube
                                        ─ /api/voice/tts        ─ Gradium
                                        ─ safety phrases if AI fails
```

## Repository structure

```text
speak-app/
├── ios/SpeakAAC/            # SwiftUI app: Views (Home, Reply, Topics, Keyboard, Explore, Settings), GazeTracker, AudioManager, APIClient
├── backend/app/             # FastAPI: main.py, services/ (nemotron, openai_chat, news, music_search, youtube_search, gradium_voice)
├── backend/tests/           # pytest suite
├── docs/                    # pitch deck
├── PRD.md                   # product requirements
└── backup/                  # archived fine-tunes, not deployed (see backup/README.md)
    ├── nemotron-bolt-e4b-lora/        # Nemotron Bolt E4B LoRA: configs, adapters, eval script, results
    ├── distil-labs-lfm2.5-finetune/   # earlier LFM2.5 distillation pipeline
    ├── on-device-lfm2.5/              # earlier on-device llama.cpp integration
    └── README-distil-labs-track.md    # previous README
```

## Quick start

**Backend**
```bash
cd backend
cp .env.example .env   # add NEMOTRON_API_KEY (Nebius Token Factory); optional OPENAI_API_KEY, GRADIUM_API_KEY
uv sync --python 3.12
uv run pytest -v
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
```

**iOS app**
1. Open `ios/SpeakAAC.xcodeproj` in Xcode, select the **SpeakAAC** target and choose your team under **Signing & Capabilities**.
2. Connect an iPhone with a TrueDepth camera and press **⌘R**.
3. In the app's **Settings**, set the backend URL (your server or tunnel URL).
4. Grant Camera (eye gaze), Microphone and Speech Recognition permissions on first launch.
