import json
import subprocess
import sys
import time
import urllib.request

BASE = "/Users/lenah/Downloads/Speak 1.0/speak-aac"
LLAMA_SERVER = f"{BASE}/tools/llama-bin/llama-b11669/llama-server"
MODEL = sys.argv[1]
PORT = sys.argv[2] if len(sys.argv) > 2 else "8091"
SYS_PROMPT = json.load(open(f"{BASE}/dataset-uploads/root-v1/job_description.json"))["task_description"]
TEST_ROWS = [json.loads(l) for l in open(f"{BASE}/relabel-traces-test/full-1/output/new/test.jsonl")]

proc = subprocess.Popen(
    [LLAMA_SERVER, "-m", MODEL, "--jinja", "--port", PORT, "-ngl", "99", "-c", "2048"],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)
try:
    for _ in range(60):
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=1) as r:
                if r.status == 200:
                    break
        except Exception:
            time.sleep(0.25)

    valid_json = exact_8 = unique_8 = 0
    latencies = []
    tokens = []
    bad = []
    for i, row in enumerate(TEST_ROWS):
        u = row["messages"][-2]["content"]
        payload = json.dumps({
            "messages": [
                {"role": "system", "content": SYS_PROMPT},
                {"role": "user", "content": u},
            ],
            "temperature": 0.0,
            "max_tokens": 256,
        }).encode()
        req = urllib.request.Request(
            f"http://127.0.0.1:{PORT}/v1/chat/completions",
            data=payload,
            headers={"Content-Type": "application/json"},
        )
        t0 = time.perf_counter()
        with urllib.request.urlopen(req, timeout=30) as r:
            res = json.loads(r.read().decode())
        latencies.append((time.perf_counter() - t0) * 1000)
        tokens.append(res.get("usage", {}).get("completion_tokens", 0))
        content = res["choices"][0]["message"]["content"].strip()
        try:
            obj = json.loads(content)
            if isinstance(obj, dict) and list(obj.keys()) == ["phrases"] and isinstance(obj["phrases"], list):
                valid_json += 1
                ps = [p.strip() for p in obj["phrases"] if isinstance(p, str) and p.strip()]
                if len(ps) == 8:
                    exact_8 += 1
                    if len(set(p.lower() for p in ps)) == 8:
                        unique_8 += 1
                    else:
                        bad.append((i, "dup", u[:60]))
                else:
                    bad.append((i, f"len={len(ps)}", u[:60]))
            else:
                bad.append((i, "schema", u[:60]))
        except Exception as e:
            bad.append((i, f"json_err:{e}", u[:60]))

    latencies.sort()
    p50 = latencies[len(latencies) // 2]
    p95 = latencies[int(len(latencies) * 0.95)]
    avg_tok = sum(tokens) / len(tokens)
    avg_ms = sum(latencies) / len(latencies)
    print(f"MODEL: {MODEL}")
    print(f"TEST ROWS: {len(TEST_ROWS)} | valid_json={valid_json}/{len(TEST_ROWS)} | exact_8={exact_8}/{len(TEST_ROWS)} | unique_8={unique_8}/{len(TEST_ROWS)}")
    print(f"LATENCY (Apple M4 Metal): avg={avg_ms:.0f} ms, p50={p50:.0f} ms, p95={p95:.0f} ms | avg_tokens={avg_tok:.1f} (~{avg_tok/(avg_ms/1000):.1f} tok/s)")
    if bad:
        print(f"BAD ({len(bad)}):", bad[:5])
finally:
    proc.terminate()
    proc.wait(timeout=5)
