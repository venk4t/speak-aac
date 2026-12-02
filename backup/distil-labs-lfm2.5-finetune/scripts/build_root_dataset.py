import json
import os
import random
import re

BASE_DIR = "/Users/lenah/Downloads/Speak 1.0/speak-aac"
RAW_DIR = os.path.join(BASE_DIR, "raw-inputs")
OUT_DIR = os.path.join(BASE_DIR, "dataset-uploads", "root-v1")
os.makedirs(OUT_DIR, exist_ok=True)


def apply_sed_command(in_str, sed_command):
    begin_index = sed_command.index("s/")
    second_slash_index = sed_command[begin_index + 2 :].index("/") + begin_index + 2
    third_slash_index = sed_command[second_slash_index + 1 :].index("/") + second_slash_index + 1
    source_substr = sed_command[begin_index + 2 : second_slash_index]
    dest_substr = sed_command[second_slash_index + 1 : third_slash_index]
    if source_substr not in in_str:
        return in_str
    return in_str.replace(source_substr, dest_substr)


def load_corrected_tdc():
    with open(os.path.join(RAW_DIR, "turk-dialogues.txt"), "rt", encoding="utf-8") as f:
        data_lines = f.readlines()
    chain_id_to_idx = {}
    for i, line in enumerate(data_lines):
        parts = line.split("\t")
        if len(parts) > 1:
            chain_id_to_idx[parts[1]] = i

    with open(os.path.join(RAW_DIR, "turk_dialogues_corrections.txt"), "rt", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            parts = line.split(" ", 2)
            if len(parts) < 3:
                continue
            _, chain_id, corrections = parts
            if chain_id not in chain_id_to_idx:
                continue
            idx = chain_id_to_idx[chain_id]
            corrs = " " + corrections.strip()
            sed_cmds = ["s/" + c for c in corrs.split(" s/")[1:]]
            cur = data_lines[idx]
            for cmd in sed_cmds:
                cur = apply_sed_command(cur, cmd)
            data_lines[idx] = cur

    records = []
    for line in data_lines[1:]:
        cols = line.rstrip("\n").split("\t")
        if len(cols) >= 8:
            records.append({"split": cols[0], "id": cols[1], "turns": cols[2:8]})
    return records


def clean_utterance(text):
    text = text.strip()
    text = re.sub(r"\s+", " ", text)
    text = re.sub(r"\s+([?.!,])", r"\1", text)
    # Normalize ALL-CAPS lines (common in raw Turk Dialogues)
    letters = [c for c in text if c.isalpha()]
    if letters and sum(1 for c in letters if c.isupper()) / len(letters) > 0.75:
        text = text.lower()
        text = re.sub(r"(^|[.!?]\s+)([a-z])", lambda m: m.group(1) + m.group(2).upper(), text)
        text = re.sub(r"\bi\b", "I", text)
        text = re.sub(r"\bi'([a-z]+)\b", lambda m: "I'" + m.group(1), text)
    return text.strip()


def make_seed_train_rows():
    seeds = [
        # 6 RESPOND examples (grounded in TDC train style + ALS caregiving)
        (
            "Mode: respond\nPartner: Would you like to sit down?",
            [
                "Yes, please help me sit down.",
                "No, I'm fine right now.",
                "Maybe in a few minutes.",
                "Could we move to the couch?",
                "Yes, I'm getting a little tired.",
                "I'd rather lie back instead.",
                "Wait a second, let me adjust.",
                "Sure, can you pull up a chair?",
            ],
        ),
        (
            "Mode: respond\nPartner: Are you feeling hungry? I can make soup or pasta.",
            [
                "Soup sounds great, thank you.",
                "I'd love some pasta please.",
                "I'm not hungry right now.",
                "Just a small bowl of soup.",
                "Can I have some water first?",
                "Whatever is easiest for you.",
                "Maybe in about an hour.",
                "Could we have something else instead?",
            ],
        ),
        (
            "Mode: respond\nPartner: What time do you want to leave?",
            [
                "Let's leave in about fifteen minutes.",
                "Whenever you're ready.",
                "Can we go around noon?",
                "I need a little more time.",
                "Let's leave right now.",
                "How long will it take to get there?",
                "Maybe we should go a bit later.",
                "I don't feel up to going today.",
            ],
        ),
        (
            "Mode: respond\nPartner: Did you sleep okay last night?",
            [
                "Yes, I slept pretty well.",
                "Not really, I woke up a lot.",
                "I'm still feeling pretty tired.",
                "Much better than the night before.",
                "My neck was a little sore.",
                "I had trouble falling asleep.",
                "How did you sleep?",
                "I could use a nap later.",
            ],
        ),
        (
            "Mode: respond\nContext: Me: Can you open the window?\nPartner: Yes, of course. Is it too warm in here for you?",
            [
                "Yes, it feels a bit stuffy.",
                "Just a little fresh air would help.",
                "Actually, could we turn on the fan?",
                "That's much better, thank you.",
                "Just open it halfway please.",
                "Yes, I'm feeling pretty hot.",
                "No, I just wanted to hear outside.",
                "Can we lower the thermostat too?",
            ],
        ),
        (
            "Mode: respond\nPartner: Do you want to watch a movie on Netflix with me?",
            [
                "Yes, I'd love that.",
                "Sure, what do you want to watch?",
                "Let's watch a comedy.",
                "Not right now, maybe later tonight.",
                "I'm a bit too tired for a movie.",
                "How about a short TV episode instead?",
                "You pick, I'm happy with anything.",
                "Can we turn on the subtitles?",
            ],
        ),
        # 6 INITIATE examples across core topics (zero exact overlap with test traces)
        (
            "Mode: initiate\nTopic: Food & Drink\nContext: afternoon snack",
            [
                "Could I have some water, please?",
                "I'm starting to feel hungry.",
                "What are we having for dinner?",
                "Could I get a cup of tea?",
                "I'd love a small snack right now.",
                "Could we eat a little earlier today?",
                "Is there any fruit in the kitchen?",
                "Just something light would be nice.",
            ],
        ),
        (
            "Mode: initiate\nTopic: Bathroom\nContext: afternoon",
            [
                "I need to use the bathroom.",
                "Can you help me to the bathroom soon?",
                "I need the bathroom right now, please.",
                "Could you help me wash my hands?",
                "Can you close the door for privacy?",
                "I'm ready to come back out now.",
                "Could I have some tissues, please?",
                "Please give me a few minutes in here.",
            ],
        ),
        (
            "Mode: initiate\nTopic: Emergency\nContext: immediate alert",
            [
                "I need help right now!",
                "Please come here immediately.",
                "I'm having trouble breathing.",
                "Please call 911 right away.",
                "Something is wrong with my breathing device.",
                "Please call my doctor.",
                "I'm in severe pain right now.",
                "Don't leave me alone right now.",
            ],
        ),
        (
            "Mode: initiate\nTopic: Love & Family\nContext: quiet evening together",
            [
                "I love you so much.",
                "Thank you for always being here for me.",
                "Can I have a hug?",
                "How is everyone in the family doing?",
                "I'm so grateful for everything you do.",
                "Let's call the kids later.",
                "I've been thinking about you today.",
                "It means a lot having you here.",
            ],
        ),
        (
            "Mode: initiate\nTopic: Outside\nContext: weekend morning",
            [
                "Can we go outside for a bit?",
                "I'd love some fresh air today.",
                "What's the weather like right now?",
                "Let's sit out on the porch.",
                "Could we go for a walk in the park?",
                "Can we open the blinds to see outside?",
                "It looks like a really nice day out.",
                "Let's grab a jacket before heading out.",
            ],
        ),
        (
            "Mode: initiate\nTopic: Medicine & Care",
            [
                "Is it time for my next medication?",
                "I think I need some pain medicine.",
                "Could you check my medication schedule?",
                "We should refill my prescription soon.",
                "Can you help clear my throat?",
                "Let's write down a question for the doctor.",
                "When is my next appointment?",
                "Could you check my breathing equipment?",
            ],
        ),
    ]
    rows = []
    for user_text, phrases in seeds:
        assert len(phrases) == 8, f"Expected 8 phrases, got {len(phrases)}"
        assert len(set(p.lower() for p in phrases)) == 8, "Duplicate phrases in seed"
        rows.append(
            {
                "messages": [
                    {"role": "user", "content": user_text},
                    {"role": "assistant", "content": json.dumps({"phrases": phrases}, ensure_ascii=False)},
                ]
            }
        )
    return rows


def make_test_traces(records):
    rng = random.Random(42)
    test_records = [r for r in records if r["split"] == "test"]
    rng.shuffle(test_records)

    traces = []
    seen_inputs = set()

    # 80 real TDC test partner turns (60 single-turn + 20 2-turn with context)
    single_count = 0
    multi_count = 0
    for rec in test_records:
        if single_count >= 60 and multi_count >= 20:
            break
        t1 = clean_utterance(rec["turns"][0])
        t2 = clean_utterance(rec["turns"][1])
        t3 = clean_utterance(rec["turns"][2])
        if len(t1) < 8 or len(t1) > 160:
            continue

        if single_count < 60:
            # Use turn 1 (or turn 3 if shorter/clearer) as partner utterance
            user_prompt = f"Mode: respond\nPartner: {t1}"
            if user_prompt not in seen_inputs:
                seen_inputs.add(user_prompt)
                traces.append({"messages": [{"role": "user", "content": user_prompt}]})
                single_count += 1
        elif multi_count < 20:
            if len(t2) < 4 or len(t3) < 8 or len(t3) > 160:
                continue
            user_prompt = f"Mode: respond\nContext: Partner: {t1} | Me: {t2}\nPartner: {t3}"
            if user_prompt not in seen_inputs:
                seen_inputs.add(user_prompt)
                traces.append({"messages": [{"role": "user", "content": user_prompt}]})
                multi_count += 1

    # 40 INITIATE prompts across all 10 topics (4 per topic)
    initiate_prompts = [
        # Food & Drink
        "Mode: initiate\nTopic: Food & Drink",
        "Mode: initiate\nTopic: Food & Drink\nContext: morning breakfast",
        "Mode: initiate\nTopic: Food & Drink\nContext: at a restaurant",
        "Mode: initiate\nTopic: Food & Drink\nContext: thirsty after talking",
        # Bathroom
        "Mode: initiate\nTopic: Bathroom",
        "Mode: initiate\nTopic: Bathroom\nContext: getting ready for bed",
        "Mode: initiate\nTopic: Bathroom\nContext: morning routine",
        "Mode: initiate\nTopic: Bathroom\nContext: urgent need",
        # Love & Family
        "Mode: initiate\nTopic: Love & Family",
        "Mode: initiate\nTopic: Love & Family\nContext: talking with spouse",
        "Mode: initiate\nTopic: Love & Family\nContext: family visiting",
        "Mode: initiate\nTopic: Love & Family\nContext: missing a friend",
        # Emergency
        "Mode: initiate\nTopic: Emergency",
        "Mode: initiate\nTopic: Emergency\nContext: breathing difficulty",
        "Mode: initiate\nTopic: Emergency\nContext: equipment issue",
        "Mode: initiate\nTopic: Emergency\nContext: sudden severe pain",
        # Outside
        "Mode: initiate\nTopic: Outside",
        "Mode: initiate\nTopic: Outside\nContext: sunny afternoon",
        "Mode: initiate\nTopic: Outside\nContext: going on an errand",
        "Mode: initiate\nTopic: Outside\nContext: feeling cooped up indoors",
        # Comfort & Pain
        "Mode: initiate\nTopic: Comfort & Pain",
        "Mode: initiate\nTopic: Comfort & Pain\nContext: sitting in wheelchair",
        "Mode: initiate\nTopic: Comfort & Pain\nContext: room temperature",
        "Mode: initiate\nTopic: Comfort & Pain\nContext: neck or shoulder ache",
        # Medicine & Care
        "Mode: initiate\nTopic: Medicine & Care\nContext: evening meds",
        "Mode: initiate\nTopic: Medicine & Care\nContext: medication schedule",
        "Mode: initiate\nTopic: Medicine & Care\nContext: before a doctor appointment",
        "Mode: initiate\nTopic: Medicine & Care\nContext: suction or breathing care",
        # Feelings
        "Mode: initiate\nTopic: Feelings",
        "Mode: initiate\nTopic: Feelings\nContext: feeling overwhelmed",
        "Mode: initiate\nTopic: Feelings\nContext: having a good day",
        "Mode: initiate\nTopic: Feelings\nContext: feeling tired",
        # Entertainment
        "Mode: initiate\nTopic: Entertainment",
        "Mode: initiate\nTopic: Entertainment\nContext: watching TV together",
        "Mode: initiate\nTopic: Entertainment\nContext: listening to music or podcasts",
        "Mode: initiate\nTopic: Entertainment\nContext: browsing news or sports",
        # Small Talk
        "Mode: initiate\nTopic: Small Talk",
        "Mode: initiate\nTopic: Small Talk\nContext: greeting a visitor",
        "Mode: initiate\nTopic: Small Talk\nContext: asking about someone's day",
        "Mode: initiate\nTopic: Small Talk\nContext: weekend plans",
    ]
    for p in initiate_prompts:
        if p not in seen_inputs:
            seen_inputs.add(p)
            traces.append({"messages": [{"role": "user", "content": p}]})

    return traces, single_count, multi_count, len(initiate_prompts)


def write_files():
    records = load_corrected_tdc()
    seed_rows = make_seed_train_rows()
    traces, s_cnt, m_cnt, i_cnt = make_test_traces(records)

    # Save cleaned TDC reference for later inspection
    with open(os.path.join(BASE_DIR, "raw-inputs", "tdc-cleaned.jsonl"), "wt", encoding="utf-8") as f:
        for r in records:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")

    task_description = (
        "You are an assistive communication phrase suggester for a person with ALS who communicates by eye tracking.\n\n"
        "Given an input in one of two modes:\n"
        "- Mode: respond — generate 8 likely spoken responses to what the conversation partner just said. "
        "Cover a realistic range of intents (e.g., yes/accept, no/decline, a specific choice or preference, "
        "maybe/later, a follow-up question, a polite reaction, and a clarifying or alternative option).\n"
        "- Mode: initiate — generate 8 natural spoken conversation starters for the chosen topic (and context, if given). "
        "Cover practical needs, polite requests, feelings, and open-ended prompts relevant to that topic.\n\n"
        "Rules:\n"
        "1. Output a valid JSON object with a single key \"phrases\" containing an array of exactly 8 distinct strings: "
        "{\"phrases\": [\"...\", ...]}.\n"
        "2. Write every phrase in natural, concise first-person spoken English (typically 2 to 10 words) "
        "that an adult would actually say out loud via text-to-speech.\n"
        "3. Never sound like an AI assistant. Never repeat or paraphrase the same intent twice.\n"
        "4. Output ONLY the raw JSON object, with no markdown code fences or extra text."
    )

    judge_instructions = (
        "Evaluate the predicted JSON phrase suggestions for an ALS eye-tracking AAC user.\n\n"
        "First check hard format validity:\n"
        "- The prediction must be a single raw JSON object (no markdown fences or extra text) "
        "with key \"phrases\" containing a list of exactly 8 non-empty strings.\n"
        "If this hard format check fails (invalid JSON, wrong key, markdown fences, extra text, or not exactly 8 strings), "
        "output <score>0.0</score>.\n\n"
        "Otherwise, score these 5 criteria (0.20 each, sum to 0.0-1.0):\n"
        "1. Mode compliance (+0.20): For \"Mode: respond\", all 8 phrases are direct responses to the partner's utterance; "
        "for \"Mode: initiate\", all 8 phrases genuinely initiate a conversation on the given topic rather than sounding like passive replies.\n"
        "2. Relevance & fit (+0.20): All 8 phrases fit the specific partner message or topic/context naturally "
        "(e.g., if the partner offered two choices, both choices plus declining/alternatives appear; if Topic is Emergency, phrases reflect urgent safety/medical help).\n"
        "3. Intent diversity (+0.20): The 8 phrases cover genuinely distinct communicative intents with no duplicates or near-duplicates "
        "(e.g., affirmative, negative, conditional/later, specific preference, follow-up question).\n"
        "4. Natural human AAC speech (+0.20): Every phrase sounds like natural first-person adult spoken English suited for text-to-speech—"
        "never robotic, formal boilerplate, or AI-assistant phrasing.\n"
        "5. Conciseness (+0.20): Phrases are brief and easy to scan by eye gaze (typically 1-12 words each, not long multi-sentence paragraphs).\n\n"
        "Output ONLY the final numeric score between 0.0 and 1.0 inside <score>...</score>, for example <score>0.8</score>."
    )

    job_desc = {
        "task_description": task_description,
        "llm_as_a_judge_instructions": judge_instructions,
    }

    config_yaml = """base:
  task: question-answering
  student_model_name: LFM2.5-1.2B-Instruct
  teacher_model_name: zai.glm-5.3-low-thinking
  llm_num_parallel_requests: 32
tuning:
  num_train_epochs: 3
  per_device_train_batch_size: 4
  gradient_accumulation_steps: 4
  learning_rate: 2e-4
evaluation:
  llm_as_a_judge_model_name: zai.glm-5.3-low-thinking
trace_processing:
  relabel: true
  relevance_filtering: false
  num_test_relabelled: 120
  observation_format: openai_messages
synthgen:
  output_is_json: true
  train_generation_target: 1500
  validation_instructions: >-
    Verify the example strictly: (1) The output must be a valid JSON object {"phrases": [...]}
    with exactly 8 non-empty, unique strings and no markdown fences. (2) For "Mode: respond",
    every phrase must be a natural, direct first-person response to the partner's message covering
    diverse intents (yes, no, specific choice, maybe/later, follow-up). (3) For "Mode: initiate",
    every phrase must be a natural first-person conversation starter for the given topic, not a
    passive reply. (4) Reject if any phrase is duplicated/near-duplicated, sounds like an AI
    assistant, exceeds 14 words, or does not fit the mode or topic.
"""

    with open(os.path.join(OUT_DIR, "job_description.json"), "wt", encoding="utf-8") as f:
        json.dump(job_desc, f, indent=2, ensure_ascii=False)
    with open(os.path.join(OUT_DIR, "config.yaml"), "wt", encoding="utf-8") as f:
        f.write(config_yaml)
    with open(os.path.join(OUT_DIR, "train.jsonl"), "wt", encoding="utf-8") as f:
        for row in seed_rows:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")
    with open(os.path.join(OUT_DIR, "traces.jsonl"), "wt", encoding="utf-8") as f:
        for row in traces:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")

    print(f"Built root-v1: train={len(seed_rows)} seeds, traces={len(traces)} (respond_1turn={s_cnt}, respond_2turn={m_cnt}, initiate={i_cnt})")


if __name__ == "__main__":
    write_files()
