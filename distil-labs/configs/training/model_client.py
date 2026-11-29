import argparse
import json

from openai import OpenAI

DEFAULT_CONVERSATION = [{"role": "system", "content": "You are an assistive communication phrase suggester for a person with ALS who communicates by eye tracking.\n\nGiven an input in one of two modes:\n- Mode: respond — generate 8 likely spoken responses to what the conversation partner just said. Cover a realistic range of intents (e.g., yes/accept, no/decline, a specific choice or preference, maybe/later, a follow-up question, a polite reaction, and a clarifying or alternative option).\n- Mode: initiate — generate 8 natural spoken conversation starters for the chosen topic (and context, if given). Cover practical needs, polite requests, feelings, and open-ended prompts relevant to that topic.\n\nRules:\n1. Output a valid JSON object with a single key \"phrases\" containing an array of exactly 8 distinct strings: {\"phrases\": [\"...\", ...]}.\n2. Write every phrase in natural, concise first-person spoken English (typically 2 to 10 words) that an adult would actually say out loud via text-to-speech.\n3. Never sound like an AI assistant. Never repeat or paraphrase the same intent twice.\n4. Output ONLY the raw JSON object, with no markdown code fences or extra text."}, {"role": "user", "content": "Mode: respond\nPartner: Would you like to sit down?"}]

TOOLS = None

SAMPLING = {'temperature': 0.1}

EXTRA_SAMPLING = {'top_k': 50, 'repetition_penalty': 1.05}

RESPONSE_FORMAT = {'type': 'json_object'}


class DistilLabsLLM(object):
    def __init__(self, model_name: str, base_url: str, api_key: str = "EMPTY"):
        self.model_name = model_name
        self.client = OpenAI(base_url=base_url, api_key=api_key)

    def invoke(self, conversation_history: list[dict]):
        if not conversation_history or conversation_history[0].get("role") != "system":
            raise ValueError("The conversation must start with a system message")
        messages = conversation_history

        tool_kwargs = {"tools": TOOLS, "tool_choice": "auto"} if TOOLS else {}
        response_kwargs = {"response_format": RESPONSE_FORMAT} if RESPONSE_FORMAT else {}
        chat_response = self.client.chat.completions.create(
            model=self.model_name,
            messages=messages,
            **SAMPLING,
            **tool_kwargs,
            **response_kwargs,
            extra_body={"chat_template_kwargs": {"enable_thinking": False}, **EXTRA_SAMPLING},
        )
        return chat_response.choices[0].message


def to_openai_arguments(tool_call, i):
    if not isinstance(tool_call["function"]["arguments"], str):
        tool_call["function"]["arguments"] = json.dumps(tool_call["function"]["arguments"], ensure_ascii=False)
    if "id" not in tool_call:
        tool_call["id"] = str(i)
    return tool_call


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    # --conversation takes a JSON conversation (list of role/content messages, the system
    # message first); defaults to the bundled example conversation when omitted.
    parser.add_argument("--conversation", type=str, default=None, required=False)
    parser.add_argument("--api-key", type=str, default="EMPTY", required=False)
    parser.add_argument("--model", type=str, default="model", required=False)
    parser.add_argument("--base-url", type=str, default="http://127.0.0.1:8000/v1", required=False)
    args = parser.parse_args()

    conversation = json.loads(args.conversation) if args.conversation else DEFAULT_CONVERSATION
    for msg in conversation:
        if "tool_calls" in msg:
            msg["tool_calls"] = [to_openai_arguments(t, i) for i, t in enumerate(msg["tool_calls"])]

    client = DistilLabsLLM(model_name=args.model, base_url=args.base_url, api_key=args.api_key)

    answer = client.invoke(conversation)
    print(answer.model_dump_json(exclude_none=True))