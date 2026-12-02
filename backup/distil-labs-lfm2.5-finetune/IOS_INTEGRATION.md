# Speak AAC — iOS Integration Guide

## 1. Model Files (GGUF — Ready for `llama.cpp` / SwiftLlama / MLX / Local Server)

Located in `/Users/lenah/Downloads/Speak 1.0/speak-aac/models/`:
- **Best accuracy for iPhone (recommended):** `speak-aac-1.2b-iter2-Q4_K_M.gguf` (**697 MB**, score **0.9157**, 100% valid 8-phrase JSON, ~900 ms on Apple M4)
- **Higher precision (Mac / high-RAM iPhone):** `speak-aac-1.2b-iter2-Q8_0.gguf` (**1.2 GB**, score **0.9157**)
- **Ultra-light / fastest for older iPhones:** `speak-aac-350m-iter1-Q8_0.gguf` (**362 MB**, score **0.8441**, ~423 ms, 100% valid 8-phrase JSON) or `speak-aac-350m-iter1-Q4_K_M.gguf` (**219 MB**)

## 2. Exact System Prompt (MUST send verbatim!)

Always send this exact system prompt (the model was trained and evaluated with it):

```text
You are an assistive communication phrase suggester for a person with ALS who communicates by eye tracking.

Given an input in one of two modes:
- Mode: respond — generate 8 likely spoken responses to what the conversation partner just said. Cover a realistic range of intents (e.g., yes/accept, no/decline, a specific choice or preference, maybe/later, a follow-up question, a polite reaction, and a clarifying or alternative option).
- Mode: initiate — generate 8 natural spoken conversation starters for the chosen topic (and context, if given). Cover practical needs, polite requests, feelings, and open-ended prompts relevant to that topic.

Rules:
1. Output a valid JSON object with a single key "phrases" containing an array of exactly 8 distinct strings: {"phrases": ["...", ...]}.
2. Write every phrase in natural, concise first-person spoken English (typically 2 to 10 words) that an adult would actually say out loud via text-to-speech.
3. Never sound like an AI assistant. Never repeat or paraphrase the same intent twice.
4. Output ONLY the raw JSON object, with no markdown code fences or extra text.
```

## 3. Exact User Prompt Formats

### Screen 2: `Record` Button (`Mode: respond`)
Single-turn (when partner speaks):
```text
Mode: respond
Partner: <transcribed partner speech from mic STT>
```
Multi-turn (when keeping the previous exchange as context):
```text
Mode: respond
Context: Partner: <previous partner line> | Me: <phrase user selected>
Partner: <latest transcribed partner speech>
```

### Screen 4: `Speak` Button (`Mode: initiate`)
When the user gazes a topic icon (standalone):
```text
Mode: initiate
Topic: Food & Drink
```
Optional situation context (e.g., time of day):
```text
Mode: initiate
Topic: Comfort & Pain
Context: evening
```
Supported starter topics (and any custom topic string works too):
`Food & Drink`, `Bathroom`, `Love & Family`, `Emergency`, `Outside`, `Comfort & Pain`, `Medicine & Care`, `Feelings`, `Entertainment`, `Small Talk`

## 4. Recommended Inference Settings
- **Temperature:** `0.1` – `0.2` (or `0.0` greedy for deterministic stage demos)
- **Max tokens:** `200` (typical output is 60–90 tokens)
- **Chat template:** Use the model's embedded GGUF chat template (`--jinja` in `llama.cpp`).
- **Output schema:** Parse JSON `{"phrases": [String]}` (8 strings → render directly into the 8 phrase bubbles; tap/gaze bubble → send string to **Gradium TTS** with **`AVSpeechSynthesizer`** automatic offline fallback!).

## 5. Quick Local Server Command (for Mac / iOS Simulator Testing)
```bash
"/Users/lenah/Downloads/Speak 1.0/speak-aac/tools/llama-bin/llama-b11669/llama-server" \
  -m "/Users/lenah/Downloads/Speak 1.0/speak-aac/models/speak-aac-1.2b-iter2-Q4_K_M.gguf" \
  --jinja --port 8080 -ngl 99 -c 2048
```
Then call `http://127.0.0.1:8080/v1/chat/completions` with OpenAI-compatible JSON!
