import json
import subprocess
import sys
import time
import urllib.request

BASE = "/Users/lenah/Downloads/Speak 1.0/speak-aac"
LLAMA_SERVER = f"{BASE}/tools/llama-bin/llama-b11669/llama-server"
MODEL = sys.argv[1] if len(sys.argv) > 1 else f"{BASE}/models/speak-aac-1.2b-iter1-Q4_K_M.gguf"
JOB_DESC = json.load(open(f"{BASE}/dataset-uploads/root-v1/job_description.json"))
SYS_PROMPT = JOB_DESC["task_description"]

TESTS = [
    ("Record: choice question", "Mode: respond\nPartner: Are you hungry? I can make soup or pasta."),
    ("Record: caregiving check-in", "Mode: respond\nPartner: Are you comfortable or do you want me to adjust your pillow?"),
    ("Speak: Emergency", "Mode: initiate\nTopic: Emergency"),
    ("Speak: Food & Drink", "Mode: initiate\nTopic: Food & Drink"),
    ("Speak: Love & Family", "Mode: initiate\nTopic: Love & Family\nContext: talking with spouse"),
]

proc = subprocess.Popen(
    [LLAMA_SERVER, "-m", MODEL, "--jinja", "--port", "8089", "-ngl", "99", "-c", "2048"],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)
try:
    # Wait for server health
    for _ in range(40):
        try:
            with urllib.request.urlopen("http://127.0.0.1:8089/health", timeout=1) as r:
                if r.status == 200:
                    break
        except Exception:
            time.sleep(0.25)

    for label, prompt in TESTS:
        payload = json.dumps({
            "messages": [
                {"role": "system", "content": SYS_PROMPT},
                {"role": "user", "content": prompt},
            ],
            "temperature": 0.2,
            "max_tokens": 256,
        }).encode()
        req = urllib.request.Request(
            "http://127.0.0.1:8089/v1/chat/completions",
            data=payload,
            headers={"Content-Type": "application/json"},
        )
        t0 = time.perf_counter()
        with urllib.request.urlopen(req, timeout=30) as r:
            res = json.loads(r.read().decode())
        dt_ms = (time.perf_counter() - t0) * 1000
        content = res["choices"][0]["message"]["content"].strip()
        usage = res.get("usage", {})
        try:
            obj = json.loads(content)
            ps = obj.get("phrases", [])
            ok = f"VALID JSON ({len(ps)} phrases)"
        except Exception as e:
            ps = []
            ok = f"INVALID JSON ({e})"
        print(f"=== {label} | {dt_ms:.0f} ms | {usage.get('completion_tokens', '?')} tok | {ok} ===")
        if ps:
            for i, p in enumerate(ps, 1):
                print(f"  {i}. {p}")
        else:
            print("  RAW:", content[:200])
finally:
    proc.terminate()
    proc.wait(timeout=5)
