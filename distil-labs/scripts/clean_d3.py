import json
import os
import re
import shutil

SRC = "/Users/lenah/Downloads/Speak 1.0/speak-aac/synthetic-data-generation-train/topup-2/output/new"
DST = "/Users/lenah/Downloads/Speak 1.0/speak-aac/dataset-uploads/d3-clean"
os.makedirs(DST, exist_ok=True)

for fname in ["config.yaml", "job_description.json", "test.jsonl"]:
    shutil.copy(os.path.join(SRC, fname), os.path.join(DST, fname))

# Keep original frozen job_description (without synthgen instructions) or same config
# Verify every train row and normalize "| Partner:" at end of Context line to "\nPartner:"
fixed_count = 0
dropped = 0
out_rows = []
seen_test_pairs = set(
    (json.loads(l)["messages"][-2]["content"].strip(), json.loads(l)["messages"][-1]["content"].strip())
    for l in open(os.path.join(SRC, "test.jsonl"))
)

for line in open(os.path.join(SRC, "train.jsonl")):
    r = json.loads(line)
    u = r["messages"][-2]["content"].strip()
    a = r["messages"][-1]["content"].strip()

    # Fix inline "| Partner: ..." or " Partner: ..." when no "\nPartner:" line exists
    if u.startswith("Mode: respond") and "\nPartner:" not in u:
        m = list(re.finditer(r"(?:\s*\|\s*|\s+)Partner:", u))
        if m:
            last = m[-1]
            u = u[: last.start()].rstrip() + "\nPartner:" + u[last.end() :]
            r["messages"][-2]["content"] = u
            fixed_count += 1

    # Validate format strictly
    ok_in = (u.startswith("Mode: respond") and "\nPartner:" in u) or (u.startswith("Mode: initiate") and "\nTopic:" in u)
    ok_out = False
    try:
        obj = json.loads(a)
        if isinstance(obj, dict) and list(obj.keys()) == ["phrases"] and isinstance(obj["phrases"], list):
            ps = [p.strip() for p in obj["phrases"] if isinstance(p, str) and p.strip()]
            if len(ps) == 8 and len(set(p.lower() for p in ps)) == 8:
                ok_out = True
    except Exception:
        pass

    if ok_in and ok_out and (u, a) not in seen_test_pairs:
        out_rows.append(r)
    else:
        dropped += 1

with open(os.path.join(DST, "train.jsonl"), "wt", encoding="utf-8") as f:
    for r in out_rows:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")

print(f"Cleaned D3 -> d3-clean: kept={len(out_rows)}, fixed_inline_partner={fixed_count}, dropped={dropped}")
