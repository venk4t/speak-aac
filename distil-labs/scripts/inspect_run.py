import json
import re
import sys
from collections import Counter

BASE = "/Users/lenah/Downloads/Speak 1.0/speak-aac"


def inspect_te():
    for name in ["r1-run1", "r1-run2"]:
        path = f"{BASE}/teacher-evaluation/{name}/output/predictions.jsonl"
        rows = [json.loads(l) for l in open(path)]
        k = "llm-as-a-judge-reference-free"
        low = [r for r in rows if (r.get(k) or 0) < 1.0]
        scores = Counter(r.get(k) for r in rows)
        print(f"{name}: total={len(rows)}, <1.0={len(low)}, scores={dict(scores)}")
        for r in low[:4]:
            u = r["prompt"][-1]["content"].replace("\n", " / ")
            p = r["prediction"]["content"]
            print(f"  LOW ({r.get(k)}): {u} -> {p[:140]}")


def inspect_synth(path, seed_count=12):
    all_rows = [json.loads(l) for l in open(path)]
    new_rows = all_rows[seed_count:]
    print(f"\nSYNTH ({path}): total={len(all_rows)}, new={len(new_rows)}")

    modes = Counter()
    topics = Counter()
    has_ctx = Counter()
    valid_json = exact_8 = unique_8 = bad_input = 0
    bad_samples = []
    word_counts = []

    for r in new_rows:
        u = r["messages"][-2]["content"].strip()
        a = r["messages"][-1]["content"].strip()
        if u.startswith("Mode: respond") and "\nPartner:" in u:
            modes["respond"] += 1
            if "\nContext:" in u:
                has_ctx["respond_ctx"] += 1
        elif u.startswith("Mode: initiate") and "\nTopic:" in u:
            modes["initiate"] += 1
            m = re.search(r"Topic:\s*([^\n]+)", u)
            if m:
                topics[m.group(1).strip()] += 1
            if "\nContext:" in u:
                has_ctx["initiate_ctx"] += 1
        else:
            bad_input += 1
            bad_samples.append(("bad_in", u[:100]))
        try:
            obj = json.loads(a)
            if isinstance(obj, dict) and list(obj.keys()) == ["phrases"] and isinstance(obj["phrases"], list):
                valid_json += 1
                ps = [p.strip() for p in obj["phrases"] if isinstance(p, str) and p.strip()]
                if len(ps) == 8:
                    exact_8 += 1
                    if len(set(p.lower() for p in ps)) == 8:
                        unique_8 += 1
                    else:
                        bad_samples.append(("dup", u[:60], ps))
                    word_counts.extend(len(p.split()) for p in ps)
                else:
                    bad_samples.append((f"len={len(ps)}", u[:60]))
            else:
                bad_samples.append(("bad_schema", u[:60]))
        except Exception as e:
            bad_samples.append(("json_err", str(e)))

    print(f"Modes: {dict(modes)}, Context: {dict(has_ctx)}, bad_input={bad_input}")
    print(f"Topics ({len(topics)}): {dict(topics)}")
    print(f"JSON: valid={valid_json}/{len(new_rows)}, exact_8={exact_8}/{len(new_rows)}, unique_8={unique_8}/{len(new_rows)}")
    if word_counts:
        print(f"Phrase words: min={min(word_counts)}, avg={sum(word_counts)/len(word_counts):.1f}, max={max(word_counts)}")
    if bad_samples:
        print("BAD SAMPLES:", bad_samples[:5])

    print("\n--- SAMPLE GENERATED ROWS ---")
    resp = [x for x in new_rows if x["messages"][-2]["content"].startswith("Mode: respond")][:2]
    init = [x for x in new_rows if x["messages"][-2]["content"].startswith("Mode: initiate")][:2]
    for r in resp + init:
        print("USER:", r["messages"][-2]["content"])
        print("ASST:", r["messages"][-1]["content"])
        print()


if __name__ == "__main__":
    inspect_te()
    smoke_path = f"{BASE}/synthetic-data-generation-train/smoke-1/output/new/train.jsonl"
    if len(sys.argv) > 1:
        smoke_path = sys.argv[1]
    inspect_synth(smoke_path, int(sys.argv[2]) if len(sys.argv) > 2 else 12)
