# Speak: Product Requirements (Hackathon Build)

**One line:** Speak turns an iPhone into an eye-controlled communication lifeline for people with ALS. NVIDIA Nemotron (via Nebius Token Factory) predicts what they want to say, and they say it in their own voice.

**AI partner (only one):** NVIDIA Nemotron 3.5 Lightning (`nvidia/Nemotron-3_5-Lightning`) on **Nebius Token Factory**.

---

## 1. Problem
- ALS takes away speech and hand movement while the mind stays intact. About 30,000 people live with ALS in the US alone, and most lose their speech.
- Eye-tracking communication devices cost **$10,000–$16,000**, and gaze typing runs at **8–15 words/min** against 150 for normal speech. Conversations move on before the patient finishes a sentence.
- Newly diagnosed patients lose more than speech: they lose their hobbies, their social life and their voice.

## 2. Users
| User | Need |
|---|---|
| **Primary:** recently diagnosed ALS patient, still has head and eye control | Talk fast, stay social, keep their identity and their voice |
| **Secondary:** family and caregivers | Understand the patient instantly, especially in urgent moments |

## 3. Product principles
1. **At most 4 choices per screen.** Large gaze cards, no clutter.
2. **One look = one action.** Dwell to select, with a pause after every selection to prevent accidental double-selects.
3. **Never an empty screen.** If AI is unavailable, built-in safety phrases appear.
4. **Sound like the person, not a machine.** First-person phrases spoken in the patient's own voice.

## 4. Features (in scope)

### 4.1 Listen: reply to the person in front of you
- Partner speaks → **on-device Apple speech recognition** transcribes it → **Nemotron** returns **8 reply options** covering different intents (yes, no, a choice, later, a question…) in about 0.5–1 s → the patient looks at one → it is spoken aloud.

### 4.2 Speak: start a conversation
- Large topic cards (Pain, Bathroom, Medicine, Family, Feelings…), each giving **8 Nemotron-generated conversation starters**.
- **Help** button (always in the top bar): one look opens Emergency phrases ("I can't breathe", "Call the nurse now").
- **Type:** eye-gaze keyboard with autocorrect and next-word prediction for anything custom. Phrases typed repeatedly are remembered.

### 4.3 Explore: stay connected to the world (Online)
| Area | What it does |
|---|---|
| **Ask** | Gaze keyboard ("Ask") or one of 4 topic cards → **Nemotron** answers in a reading card with Read Aloud, Scroll Up/Down and 3 one-look follow-up questions |
| **Watch** | YouTube inside the app (4 video cards, gaze Play/Pause/Next), **or** the patient's own platform (Prime Video, Netflix, Disney+, Apple TV), chosen in Settings |
| **Socials** | Up to 4 connected apps (Instagram, X, WhatsApp, Facebook, TikTok, LinkedIn, Threads, Reddit), chosen in Settings, each opened with one look |

### 4.4 Voice: your own voice
- **Apple Personal Voice:** the patient records about 15 minutes of speech once (ideally right after diagnosis). Speak then talks in **their own voice**, generated on the iPhone.
- Falls back to the best-quality Apple voice installed. Speech recognition also runs on the device.

### 4.5 Hands-free control
- ARKit TrueDepth eye tracking, hands-free 4-corner calibration, steadied gaze cursor, dwell selection with a 1.25 s pause after each selection.

## 5. Architecture
```
iPhone (SwiftUI)                     Backend (FastAPI)                 Nebius Token Factory
 ─ ARKit eye gaze          HTTPS      ─ /api/phrases       ──────▶   NVIDIA Nemotron 3.5
 ─ Apple speech recognition ───────▶  ─ /api/explore/gemini (Ask)     Lightning
 ─ Personal Voice (on device)         ─ /api/explore/youtube
 ─ Explore / Socials links            ─ safety phrases if AI fails
```
- iPhone app: **6.9 MB** with no AI model on the device (the earlier 697 MB on-device model is archived in `backup/`).
- Nemotron latency: about **0.5 s** for 8 phrases and **0.8 s** for an Ask answer (measured).
- Configuration (backend `.env`): `NEMOTRON_BASE_URL=https://api.tokenfactory.nebius.com/v1`, `NEMOTRON_MODEL=nvidia/Nemotron-3_5-Lightning`, `NEMOTRON_API_KEY`.

## 6. Out of scope for this build
- **Caregiver portal:** its SMS login (Vonage) and analytics (ClickHouse) are no longer available. Decision pending: hide it, or replace the login with a PIN.
- Gemini, Gradium cloud voice, local LFM2.5: code kept but switched off (`ENABLE_LEGACY_PARTNERS=false`).
- Offline AI: without a network, Speak shows built-in phrases only.
- Fine-tuned Nemotron Bolt (LoRA, trained locally on our AAC dataset): archived in `backup/`, not deployed.

## 7. Success metrics
| Metric | Target |
|---|---|
| Time from partner speaking to reply options on screen | < 2 s |
| Replies that need no typing | ≥ 80% of turns |
| Phrase format validity (8 unique phrases) | 100% (with safety-phrase backstop) |
| Selections to send a message | 1 look (vs. 30–60 keystrokes by gaze typing) |

## 8. Risks
| Risk | Mitigation |
|---|---|
| No internet → no Nemotron | Built-in safety phrases and Emergency phrases always available |
| Ask answers from memory, not live web | Show it as a conversation companion; next step: add live news context |
| Personal Voice not created yet | Best-quality Apple voice used until then |
| Medical claims | Positioned as a communication aid, not a medical device |

## 9. Next steps
1. Host our fine-tuned Nemotron on Nebius (trained on 2,245 AAC conversations) for more personal replies.
2. Head-pointer mode (nod to select) for early-stage patients.
3. Caregiver companion: urgent alerts and a daily summary written by Nemotron.
4. Live web context for Ask and Read.
