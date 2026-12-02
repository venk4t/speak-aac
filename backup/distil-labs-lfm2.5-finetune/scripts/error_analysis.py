import json
import re
import sys
from collections import Counter

pred_path = sys.argv[1]
te_path = "/Users/lenah/Downloads/Speak 1.0/speak-aac/teacher-evaluation/r1-run2/output/predictions.jsonl"

rows = [json.loads(l) for l in open(pred_path)]
te_rows = {json.loads(l)["prompt"][-1]["content"]: json.loads(l) for l in open(te_path)}

k = "llm-as-a-judge-reference-free"
groups = {"respond_1turn": [], "respond_2turn": [], "initiate_no_ctx": [], "initiate_ctx": []}
topics = {}
format_fail = 0
len_counts = Counter()
dup_fail = 0
low_rows = []

for r in rows:
    u = r["prompt"][-1]["content"]
    p = r["prediction"]["content"]
    score = r.get(k) or 0.0
    te_score = (te_rows.get(u, {}).get(k) or 0.0)

    if u.startswith("Mode: respond"):
        g = "respond_2turn" if "\nContext:" in u else "respond_1turn"
    else:
        g = "initiate_ctx" if "\nContext:" in u else "initiate_no_ctx"
        m = re.search(r"Topic:\s*([^\n]+)", u)
        if m:
            topics.setdefault(m.group(1).strip(), []).append(score)
    groups[g].append(score)

    ok_fmt = False
    reason = "ok"
    try:
        obj = json.loads(p)
        if isinstance(obj, dict) and list(obj.keys()) == ["phrases"] and isinstance(obj["phrases"], list):
            ps = [x.strip() for x in obj["phrases"] if isinstance(x, str) and x.strip()]
            len_counts[len(ps)] += 1
            if len(ps) == 8:
                if len(set(x.lower() for x in ps)) == 8:
                    ok_fmt = True
                else:
                    dup_fail += 1
                    reason = "duplicate_phrase"
            else:
                reason = f"count={len(ps)}"
        else:
            reason = "bad_schema"
    except Exception:
        reason = "invalid_json"
    if not ok_fmt:
        format_fail += 1

    if score < 0.85:
        low_rows.append((score, te_score, g, reason, u, p))

all_scores = [r.get(k) or 0.0 for r in rows]
print(f"TOTAL: {len(rows)}, mean={sum(all_scores)/len(all_scores):.4f}, score_dist={dict(sorted(Counter(all_scores).items()))}")
print(f"FORMAT: format_fail={format_fail}/{len(rows)}, dup_fail={dup_fail}, phrase_len_dist={dict(len_counts)}")
print("\nBY GROUP:")
for g, sc in groups.items():
    if sc:
        print(f"  {g:18s}: n={len(sc):2d}, mean={sum(sc)/len(sc):.4f}, <0.85={sum(1 for x in sc if x < 0.85)}")
print("\nBY TOPIC (initiate):")
for t, sc in sorted(topics.items(), key=lambda kv: sum(kv[1])/len(kv[1])):
    print(f"  {t:18s}: n={len(sc):2d}, mean={sum(sc)/len(sc):.4f}")

low_rows.sort(key=lambda x: x[0])
print(f"\nWORST {min(15, len(low_rows))} PREDICTIONS (total <0.85: {len(low_rows)}):")
for sc, tsc, g, reason, u, p in low_rows[:15]:
    print(f"  [{sc:.2f} | te={tsc:.2f} | {g} | {reason}] {u.replace(chr(10), ' / ')}")
    print(f"     PRED: {p[:220]}")
