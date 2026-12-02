# Speak

**An eye-controlled communication lifeline for people with ALS, on a regular iPhone. NVIDIA Nemotron predicts what they want to say, and they say it with one look.**

This is our submission for **Accel's AI Innovate Berlin Hackathon** (team: Lena & Venkat). Our AI partner is **NVIDIA Nemotron via Nebius Token Factory**.

---

## Live product link, any hosted URL

**[PLACEHOLDER: live demo link, to be added]**

Speak is a native iOS app, because eye tracking needs the iPhone's TrueDepth camera. The demo link runs the app in a hosted iPhone simulator in your browser. The simulator has no camera, so tap the cards instead of looking at them.

---

## What did you build, and what problem does it solve?

**The problem**

ALS takes away speech and hand movement while the mind stays intact. About 30,000 people live with ALS in the US alone, and most lose their speech.

- Eye-tracking communication devices cost **$10,000 to $16,000**.
- Gaze typing reaches **8 to 15 words per minute**, while normal speech runs at about 150. Conversations move on before the patient finishes a sentence.
- Newly diagnosed patients lose more than speech: their hobbies, their social life and their voice go with it.

**What we built**

Speak turns an iPhone into an eye-gaze communication device for recently diagnosed patients. The patient looks at a large card to select it, and Speak says the phrase out loud.

- **Reply:** the partner speaks, Apple on-device speech recognition transcribes it, and **Nemotron** returns 8 reply options covering different intents (yes, no, a choice, later, a question) in under a second. The patient looks at one and it is spoken aloud.
- **Speak:** large topic cards (Pain, Bathroom, Medicine, Family, Feelings), each giving 8 Nemotron-generated conversation starters. An eye-gaze keyboard with autocorrect and next-word prediction handles anything custom. **Help** is always one look away and opens Emergency phrases such as "I can't breathe" and "Call the nurse now".
- **Explore:** one "Ask or search anything" bar. **Nemotron decides with tool calling** which of four tools serves the request: **ChatGPT** for questions, **YouTube** for videos, **News** for live headlines summarised by Nemotron, and **Music** for song previews. The patient stays connected to their interests, not just their care needs.
- **Voice:** a natural **Gradium** voice for spoken output, with the Apple voice or **Apple Personal Voice** (the patient's own recorded voice) as the on-device fallback.
- **Hands-free control:** ARKit eye tracking, hands-free 4-corner calibration, a steadied gaze cursor, and dwell-to-select with a 1.25-second pause after each selection.

**The result:** one look sends a whole sentence instead of 30 to 60 gaze keystrokes, on a phone the patient already owns.

---

## Models and Token Factory use

All Nemotron calls go through **Nebius Token Factory** (its OpenAI-compatible API at api.tokenfactory.nebius.com/v1), from our FastAPI backend.

**1. Reply and Speak phrase engine: Nemotron 3.5 Lightning (nvidia/Nemotron-3_5-Lightning)**
- An AAC system prompt asks for strict JSON with exactly 8 first-person phrases.
- Reasoning is switched off for speed (enable_thinking = false), temperature 0.2.
- The backend repairs or tops up any reply to exactly 8 phrases.

**2. Explore agent with tool calling: Nemotron 3.5 Lightning**
- Four tools: ask_chatgpt, search_youtube, search_news and search_music. Tool choice is "required", temperature 0.
- Nemotron picks the tool and writes a short search argument. Example: "play some Beatles" becomes search_music("Beatles").
- The app shows the decision to the patient, for example "Nemotron picked Music · 1.2 s".

**3. Explore News summaries: Nemotron 3.5 Lightning**
- Summarises live Google News headlines from the last 7 days into a reading card with a title, summary, key points and follow-up questions, grounded only on those headlines.
- Also the fallback answer engine when ChatGPT is unavailable.

**4. Evaluation judge: Nemotron 3 Ultra (nvidia/Nemotron-3-Ultra-550b-a55b)**
- Scores every model on our 118 held-out AAC test conversations with the original rubric (see the next section).

**5. Fine-tuning experiment: Nemotron 3.5 Bolt E4B (open weights)**
- A LoRA fine-tune on our 2,245-example AAC dataset, trained locally with MLX on an Apple M4 and scored by the Ultra judge through Token Factory.
- Archived in the repository, not deployed.

**Other services:** OpenAI gpt-4.1-mini for the ChatGPT tab, Gradium for spoken output, the iTunes Search API for music previews, and Google News RSS for headlines.

---

## Measurable model advantage

**1. Phrase quality and speed**

We tested on 118 held-out AAC test conversations, with the same judge (Nemotron 3 Ultra on Nebius) for every model.

- **Nemotron 3.5 Lightning on Nebius (deployed):** judge score **0.615**, average latency **636 ms**, valid 8-phrase output in 113 of 118 cases (95.8%). The backend repairs the rest, so users never see an invalid reply.
- **Nemotron 3.5 Bolt E4B with our LoRA, run locally on an M4:** judge score 0.602, average latency 3,205 ms, valid output in 118 of 118 cases (100%).
- **LFM2.5-1.2B fine-tune (our previous on-device model):** judge score 0.493, average latency 946 ms, valid output in 118 of 118 cases (100%).

What this means:
- Switching to Nemotron Lightning raised phrase quality by **25% (0.493 to 0.615)** over our previous fine-tuned model, at about **0.6 seconds** per set of 8 phrases.
- The iPhone app went from carrying a 697 MB on-device model to carrying **no model at all**, so it runs on any recent iPhone.
- Caveat: the judge is also a Nemotron model, and the Ultra rubric is much harsher than the judge used in our earlier runs. Raw predictions and scores are in the repository.

**2. Explore routing**

Nemotron tool calling chose the right tool in every request we tried: "play some Beatles" went to Music, "how did Bayern do last night" to News, "funny cat videos" to YouTube, and "why is the sky blue" to ChatGPT. Each decision took about **0.9 to 1.2 seconds** on the backend and 1 to 2 seconds end to end on the phone. This is a spot check, not a benchmark.

**3. For the patient**

One look sends a full sentence. Typing the same sentence by gaze takes 30 to 60 selections at 8 to 15 words per minute.

---

## Responsible design

- **A communication aid, not a medical device.** Speak makes no diagnostic or treatment claims.
- **Never an empty screen.** If Nemotron or the internet is unavailable, built-in safety phrases appear within seconds. **Help and Emergency phrases are always one look away** and work offline.
- **Accessible by design.** At most 4 large choices per screen, and one look is one action. A 1.25-second pause after each selection prevents accidental double-selects and reduces eye fatigue.
- **Dignity and identity.** Phrases are first-person and natural, not clinical. The voice can be the patient's own (Apple Personal Voice) or a natural Gradium voice instead of a robotic one.
- **Privacy.**
  - Partner speech is transcribed **on the iPhone**, so no audio leaves the device for recognition.
  - Only the transcript text goes to Nemotron. Explore queries go to the chosen tool, and the phrase being spoken goes to Gradium.
  - We removed analytics and caregiver tracking from this build, so the backend stores no conversations.
  - API keys stay on the backend and are never bundled in the app.
- **A fallback for every AI step.** Gradium falls back to the Apple voice, ChatGPT falls back to Nemotron, and a failed tool decision falls back to Ask.

---

## Pitch Slides (Read description)

**[PLACEHOLDER: slides link]**

Our 5-slide deck is designed in the app's own look (file: docs/Speak-pitch.pptx in the repository).

1. **Speak:** "The mind stays. The voice goes." An eye-controlled communication lifeline on an iPhone.
2. **Problem:** ALS takes speech while the mind stays intact. Devices cost $10,000 to $16,000, and gaze typing reaches 8 to 15 words per minute.
3. **Product:** Reply, Speak and Explore (ChatGPT, YouTube, News, Music), all controlled by eye gaze.
4. **Tech:** Nemotron on Nebius Token Factory for phrases, tool calling and news, with our benchmark results.
5. **Business:** an iPhone instead of a $10,000 to $16,000 device, a subscription model, and go-to-market through ALS clinics and patient associations.

---

## NVIDIA Nemotron bounty

Nemotron is the core of Speak, not an add-on.

- **Brain of the conversation:** every Reply and Speak suggestion is generated by **Nemotron 3.5 Lightning** on Nebius Token Factory in about 0.6 seconds, with reasoning switched off for speed.
- **Agent:** Nemotron **tool calling** routes every Explore request to ChatGPT, YouTube, News or Music. It also writes the search query and grounds News summaries in live headlines.
- **Evaluation:** **Nemotron 3 Ultra (550B)** is our judge for all models on 118 held-out AAC test conversations.
- **Customisation:** we fine-tuned **Nemotron 3.5 Bolt E4B** (LoRA, MLX on an Apple M4) on our 2,245-example AAC dataset. It produced valid output 100% of the time and scored 0.602. Next step: host it on Nebius for more personal replies.

---

## How it works

- **iPhone app (SwiftUI):** ARKit eye gaze, Apple on-device speech recognition, Gradium or Personal Voice for spoken output.
- **Backend (FastAPI):** phrase generation, the Explore agent, News, Music, YouTube, ChatGPT and voice endpoints, plus built-in safety phrases if AI fails.
- **Nebius Token Factory:** NVIDIA Nemotron 3.5 Lightning for phrases, tool calling and news summaries.
- **Other sources:** OpenAI (ChatGPT tab), Gradium (voice), Google News RSS (headlines), iTunes Search (music previews).

## Repository structure

- **ios/SpeakAAC:** the SwiftUI app (Home, Reply, Topics, Keyboard, Explore and Settings screens; gaze tracking, audio and API client).
- **backend/app:** the FastAPI server and its services (nemotron, openai_chat, news, music_search, youtube_search, gradium_voice).
- **backend/tests:** the pytest suite.
- **docs:** the pitch deck.
- **PRD.md:** product requirements.
- **backup:** archived fine-tunes that are not deployed: the Nemotron Bolt E4B LoRA (configs, adapters, eval script, results), the earlier LFM2.5 distillation pipeline, the earlier on-device integration, and the previous README.

## Quick start

**Backend**
1. In backend/, copy .env.example to .env and add NEMOTRON_API_KEY (Nebius Token Factory). OPENAI_API_KEY and GRADIUM_API_KEY are optional.
2. Run: uv sync --python 3.12
3. Run the tests: uv run pytest -v
4. Start the server: uv run uvicorn app.main:app --host 0.0.0.0 --port 8000

**iOS app**
1. Open ios/SpeakAAC.xcodeproj in Xcode, select the SpeakAAC target and choose your team under Signing & Capabilities.
2. Connect an iPhone with a TrueDepth camera and press Cmd+R.
3. In the app's Settings, set the backend URL (your server or tunnel address).
4. Grant Camera (eye gaze), Microphone and Speech Recognition permissions on first launch.
