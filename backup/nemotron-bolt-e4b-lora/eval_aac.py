"""Evaluate an AAC phrase model on the 118 held-out test rows.

Generate + judge against any OpenAI-compatible endpoint:
  python eval_aac.py gen --base-url http://127.0.0.1:8090/v1 --model default --out results/ft.jsonl
  python eval_aac.py gen --base-url https://integrate.api.nvidia.com/v1 --model nvidia/nemotron-3.5-bolt-e4b \
      --key-env NEMOTRON_API_KEY --out results/stock.jsonl
Re-judge existing predictions (e.g. the LFM2.5 distil labs run) with the same judge:
  python eval_aac.py judge-file --pred "<path>/student-iter2-1.2b-predictions.jsonl" --out results/lfm.jsonl

Judge = Nemotron Ultra on Nebius Token Factory (needs NEMOTRON_API_KEY), using the original distil labs rubric.
"""
from __future__ import annotations

import argparse
import ast
import concurrent.futures as cf
import json
import os
import re
import statistics
import time
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DL = REPO / "backup/distil-labs-lfm2.5-finetune/datasets/d3-clean"
JOB = json.loads((DL / "job_description.json").read_text())
SYS_PROMPT = JOB["task_description"]
RUBRIC = JOB["llm_as_a_judge_instructions"]
TEST = [json.loads(l) for l in (DL / "test.jsonl").read_text().splitlines() if l.strip()]
NV_URL = os.environ.get("JUDGE_BASE_URL", "https://api.tokenfactory.nebius.com/v1")  # Nebius Token Factory
JUDGE_MODEL = os.environ.get("JUDGE_MODEL", "nvidia/Nemotron-3-Ultra-550b-a55b")
THINK_RE = re.compile(r"<think>.*?</think>", re.DOTALL)


def _env_key(name: str) -> str:
    v = os.environ.get(name, "")
    if not v:
        envf = REPO / "backend/.env"
        for line in envf.read_text().splitlines():
            if line.startswith(name + "="):
                v = line.split("=", 1)[1].strip()
    return v


def chat(base_url, model, messages, key="", temperature=0.0, max_tokens=300, extra=None, timeout=60):
    body = {"model": model, "messages": messages, "temperature": temperature, "max_tokens": max_tokens}
    body.update(extra or {})
    req = urllib.request.Request(
        f"{base_url.rstrip('/')}/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", **({"Authorization": f"Bearer {key}"} if key else {})},
    )
    t0 = time.perf_counter()
    with urllib.request.urlopen(req, timeout=timeout) as r:
        res = json.loads(r.read())
    ms = (time.perf_counter() - t0) * 1000
    return THINK_RE.sub("", res["choices"][0]["message"].get("content") or "").strip(), ms


def fmt_check(pred: str) -> tuple[bool, bool]:
    """(strict_valid: raw JSON, exactly 8 unique non-empty strings; lenient: same after stripping fences)."""
    def ok(t):
        try:
            o = json.loads(t)
        except Exception:
            return False
        ps = o.get("phrases") if isinstance(o, dict) else None
        if not isinstance(ps, list) or len(ps) != 8 or not all(isinstance(p, str) and p.strip() for p in ps):
            return False
        return len({p.strip().lower() for p in ps}) == 8
    lenient = re.sub(r"^```(?:json)?\s*|\s*```$", "", pred.strip())
    return ok(pred.strip()), ok(lenient)


def judge(user_prompt: str, reference: str, pred: str, key: str) -> float | None:
    msg = (f"{RUBRIC}\n\n### Input\n{user_prompt}\n\n### Reference answer\n{reference}\n\n"
           f"### Predicted answer\n{pred}")
    for attempt in range(3):
        try:
            out, _ = chat(NV_URL, JUDGE_MODEL, [{"role": "user", "content": msg}], key=key,
                          temperature=0.0, max_tokens=2000, timeout=120)
            m = re.findall(r"<score>\s*([0-9.]+)\s*</score>", out)
            if m:
                return max(0.0, min(1.0, float(m[-1])))
        except Exception:
            time.sleep(2 * (attempt + 1))
    return None


def summarize(rows, label):
    n = len(rows)
    strict = sum(r["strict_valid"] for r in rows)
    lenient = sum(r["lenient_valid"] for r in rows)
    scores = [r["score"] for r in rows if r.get("score") is not None]
    lat = [r["latency_ms"] for r in rows if r.get("latency_ms")]
    print(f"\n== {label}")
    print(f"valid 8-phrase JSON: strict {strict}/{n} ({strict/n:.1%}) | lenient {lenient}/{n}")
    if scores:
        print(f"judge score ({JUDGE_MODEL}): {statistics.mean(scores):.4f} over {len(scores)} rows")
    if lat:
        lat.sort()
        print(f"latency: avg {statistics.mean(lat):.0f} ms | p50 {lat[len(lat)//2]:.0f} | p95 {lat[int(len(lat)*.95)]:.0f}")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("gen")
    g.add_argument("--base-url", required=True)
    g.add_argument("--model", required=True)
    g.add_argument("--key-env", default="")
    g.add_argument("--no-think", action="store_true", help="send chat_template_kwargs enable_thinking=false")
    g.add_argument("--workers", type=int, default=1)
    g.add_argument("--limit", type=int, default=0)
    g.add_argument("--no-judge", action="store_true")
    g.add_argument("--out", required=True)
    j = sub.add_parser("judge-file")
    j.add_argument("--pred", required=True)
    j.add_argument("--out", required=True)
    a = ap.parse_args()

    jkey = _env_key("NEMOTRON_API_KEY")
    rows = []
    if a.cmd == "gen":
        key = _env_key(a.key_env) if a.key_env else ""
        extra = {"chat_template_kwargs": {"enable_thinking": False}} if a.no_think else None
        test = TEST[: a.limit] if a.limit else TEST

        def run(row):
            u, ref = row["messages"][-2]["content"], row["messages"][-1]["content"]
            try:
                pred, ms = chat(a.base_url, a.model, [{"role": "system", "content": SYS_PROMPT},
                                                     {"role": "user", "content": u}], key=key, extra=extra)
            except Exception as e:
                pred, ms = f"<error {e}>", 0
            return {"prompt": u, "reference": ref, "prediction": pred, "latency_ms": ms}

        with cf.ThreadPoolExecutor(a.workers) as ex:
            rows = list(ex.map(run, test))
    else:
        for l in Path(a.pred).read_text().splitlines():
            if not l.strip():
                continue
            d = json.loads(l)

            def unwrap(v):  # distil files store python-repr message dicts/lists
                try:
                    o = ast.literal_eval(v) if isinstance(v, str) and v[:1] in "[{" else v
                except Exception:
                    return v
                if isinstance(o, list):
                    o = [m for m in o if m.get("role") == "user"][-1]
                return o["content"] if isinstance(o, dict) else o

            rows.append({"prompt": unwrap(d["prompt"]), "reference": unwrap(d.get("completion", "")),
                         "prediction": unwrap(d["prediction"]), "latency_ms": None})

    for r in rows:
        r["strict_valid"], r["lenient_valid"] = fmt_check(r["prediction"])
    if jkey and not getattr(a, "no_judge", False):
        with cf.ThreadPoolExecutor(8) as ex:
            scores = list(ex.map(lambda r: judge(r["prompt"], r["reference"], r["prediction"], jkey)
                                 if r["strict_valid"] else 0.0, rows))
        for r, s in zip(rows, scores):
            r["score"] = s
    else:
        print("(no NEMOTRON_API_KEY -> skipping judge, format + latency only)")

    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    Path(a.out).write_text("\n".join(json.dumps(r) for r in rows) + "\n")
    summarize(rows, a.out)


if __name__ == "__main__":
    main()
