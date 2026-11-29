# speak-aac

Entry: B (TDC-referenced upload + synthgen) · Backend: CLI
Task type: question-answering · Teacher: zai.glm-5.3-low-thinking · Student(s): LFM2.5-1.2B-Instruct, LFM2.5-350M
Metric: llm-as-a-judge-reference-free · Judge: zai.glm-5.3-low-thinking, graded 0-1 rubric in job_description.json
Budget: $200.00 balance (target spend < $60) · Spent: $17.53
Review thresholds: format validity 100% (valid JSON, exactly 8 unique strings), label/quality errors <= 5%
Run sizes: smoke 128 rows, first train set 1,500 rows, top-ups 500 rows
Scope: use-case.md

Phase status: 0 done · 1 done · 2 done (job description v1 frozen) · 3 done · 4 done (stopped after iter 2 — 0.9157, 100% valid JSON, ready before midnight) · 5 done (local GGUF exported & verified)
Root Dataset: 3f84f23b-d220-4532-ba00-a18b89f94452 (D1, agreed job description v1 + 118 test rows)
Test set: 3f84f23b-d220-4532-ba00-a18b89f94452 (118 rows; groups: respond 80, initiate 38)
Target: 0.9864 (zai.glm-5.3-low-thinking mean) · Teacher score: 0.9831, 0.9898 · Noise: evaluation ±0.0068, training not measured · Base student: 0.3983 mean (LFM2.5-1.2B-Instruct: 0.3737, 0.4229), 0.0801 mean (LFM2.5-350M: 0.0729, 0.0873)
Production model: none
Best model: 73832e92-15c0-44cb-9d05-a8478934cb65 (0.9157, LFM2.5-1.2B-Instruct) · Best Dataset: 4ca198f1-1a53-4c87-a139-bfad588b1819

## Rules
- 2026-11-28: Hackathon speed rules apply (skip blind review subagents on smoke — inspect smoke rows directly; skip memory smoke for 350M/1.2B).
- 2026-11-28: Use Turk Dialogues Corrected (TDC) purely as reference material (real partner utterances in test set + style reference in 12 seeds); generate all training data with distil labs synthgen.
- 2026-11-28: Price every platform job with `--dry-run` before submitting.
- 2026-11-28: Train `LFM2.5-1.2B-Instruct` and `LFM2.5-350M` in parallel; deliver tested GGUF before midnight.

## Lineage

| # | Entity | Id | Parent | What it is | Cost $ | Status |
|---|---|---|---|---|---|---|
| D0 | Dataset (upload) | b8514ec6-8fad-46e4-a17c-5f43d85b6b1d | none | 12 curated seed train rows + 120 unlabelled test traces (80 TDC test respond + 40 initiate), job desc v1 | 0.00 | JOB_SUCCESS |
| D1 | Dataset (relabel-traces-test) | 3f84f23b-d220-4532-ba00-a18b89f94452 | D0 | Relabelled 118/120 real TDC + topic test traces into test.jsonl (80 respond, 38 initiate; 100% valid 8-phrase JSON) | 0.04 | JOB_SUCCESS |
| TE1 | TeacherEvaluation | a6aee60b-e763-4ce5-bf37-ce7bedaa79fa | D1 | Teacher eval round 1, run 1 (zai.glm-5.3-low-thinking) | 0.51 | 0.9831 |
| TE2 | TeacherEvaluation | 5f450600-79f3-4244-ba0b-5bb772b053f4 | D1 | Teacher eval round 1, run 2 (zai.glm-5.3-low-thinking) | 0.51 | 0.9898 |
| D2-smoke | Dataset (synthgen-train smoke) | 91a5f2fa-ca91-4cdd-8214-ca48981e8ed3 | D1 | 128-row smoke (229 generated, 100% valid 8-phrase JSON; caught 1 line-order slip & missing 3 topics in small sample) | 0.87 | JOB_SUCCESS |
| D2 | Dataset (synthgen-train full-1) | 5bd44e97-41e5-4cf0-a21d-752c31f6cbfa | D1 | 1,534 total rows (1,522 new: 870 respond, 652 initiate across all 10 topics; 100% valid 8-phrase JSON, 0 bad inputs) | 10.13 | JOB_SUCCESS |
| SLM1 | SLM (LFM2.5-1.2B-Instruct) | df53ae30-fe5c-407f-b541-5fcc0e4ca3e4 | D2 | Iteration 1: 3 epochs, batch 4x4, lr 2e-4 | 0.40 | 0.8928 (base 0.3737) |
| SLM2 | SLM (LFM2.5-350M) | 6436818a-7ca4-44a2-913b-2a68a9602b6b | D2 | Iteration 1: 3 epochs, batch 16x1, lr 2e-4 | 0.16 | 0.8441 (base 0.0729) |
| D3 | Dataset (synthgen-train topup-2) | e6f0eab3-418e-4a06-919e-7d3a15e2efa5 | D2 | +711 targeted rows (2,245 total); 227 multi-turn rows had inline Partner: on Context line | 4.09 | JOB_SUCCESS |
| D3-clean | Dataset (upload) | 4ca198f1-1a53-4c87-a139-bfad588b1819 | none (cleaned from D3) | Local deterministic script `scripts/clean_d3.py` fixed all 227 inline Partner: lines; kept 2,245/2,245 (100% valid 8-phrase JSON, 0 bad inputs) | 0.00 | JOB_SUCCESS |
| SLM3 | SLM (LFM2.5-1.2B-Instruct) | 887e1e47-ba35-4a1e-b94d-70cc6f752f13 | D3-clean | Iteration 2: 2,245 rows, 3 epochs, batch 4x4, lr 2e-4 (platform SkyPilot config error on reattach; refunded) | 0.00 | JOB_FAILURE |
| SLM4 | SLM (LFM2.5-350M) | 6fef5460-c274-453c-aae0-24046f4e2c6e | D3-clean | Iteration 2: 2,245 rows, 3 epochs, batch 16x1, lr 2e-4 | 0.24 | 0.8229 (rolled back vs SLM2 0.8441) |
| SLM5 | SLM (LFM2.5-1.2B-Instruct) | 73832e92-15c0-44cb-9d05-a8478934cb65 | D3-clean | Iteration 2 retry: 2,245 rows, 3 epochs, batch 4x4, lr 2e-4 | 0.58 | 0.9157 (base 0.4229, 118/118 valid JSON) |

## Ledger, test set D1 (118 rows)
Target 0.9864 · Noise: evaluation ±0.0068, training not measured · closed = (score − base) / (target − base)

| Iteration | Hypothesis | Change | Trained on | SLM | Score | By group | closed | vs best | Cost $ | Kept |
|---|---|---|---|---|---|---|---|---|---|---|
| 1a | initial train set (1.2B) | 1,522 synthgen rows + 12 seeds | D2 (1,534 rows; 100% valid 8-phrase JSON) | df53ae30-fe5c-407f-b541-5fcc0e4ca3e4 (LFM2.5-1.2B-Instruct) | 0.8928 | resp1 0.891 · resp2 0.790 · init_noctx 1.000 · init_ctx 0.935 (fmt 117/118) | 0.847 | best | 0.40 | yes |
| 1b | initial train set (350M) | 1,522 synthgen rows + 12 seeds | D2 (1,534 rows; 100% valid 8-phrase JSON) | 6436818a-7ca4-44a2-913b-2a68a9602b6b (LFM2.5-350M) | 0.8441 | resp1 0.823 · resp2 0.685 · init_noctx 0.989 · init_ctx 0.952 (fmt 118/118) | 0.844 | -0.0487 | 0.16 | kept (350M baseline) |
| 2a | multi-turn respond & casual chat continuity (1.2B) | +711 targeted rows (cleaned 227 inline Partner lines) | D3-clean (2,245 rows; 100% valid 8-phrase JSON) | 73832e92-15c0-44cb-9d05-a8478934cb65 (LFM2.5-1.2B-Instruct, retry of failed SLM3) | 0.9157 | resp1 0.907 · resp2 0.838 · init_noctx 1.000 · init_ctx 0.962 (fmt 118/118) | 0.880 | +0.0229 (best!) | 0.58 | yes |
| 2b | multi-turn respond & casual chat continuity (350M) | +711 targeted rows (cleaned 227 inline Partner lines) | D3-clean (2,245 rows; 100% valid 8-phrase JSON) | 6fef5460-c274-453c-aae0-24046f4e2c6e (LFM2.5-350M) | 0.8229 | resp1 0.838 · resp2 0.635 · init_noctx 0.967 · init_ctx 0.878 (fmt 117/118) | 0.821 | -0.0212 vs 350M best | 0.24 | rolled back |

## Log
- 2026-11-28 17:41: Checked CLI (`distil` 0.43.0, logged in as `lenahaus99@gmail.com`, balance `$200.00`), downloaded Turk Dialogues & TeamGleason MIT correction scripts.
- 2026-11-28 17:47: Uploaded D0 (`b8514ec6-8fad-46e4-a17c-5f43d85b6b1d`) with 12 seed train rows (6 respond + 6 initiate) and 120 unique unlabelled test traces (60 single-turn TDC respond, 20 2-turn TDC respond, 40 initiate across 10 topics), 0 overlap.
- 2026-11-28 21:17: Sent negative feedback to distil labs reporting SLM3 (`887e1e47-ba35-4a1e-b94d-70cc6f752f13`) failing with platform-side `InvalidSkyPilotConfigError: Found unsupported field 'max_launching_jobs_per_user'` on reattach; refunded and retried as SLM5 (`73832e92-15c0-44cb-9d05-a8478934cb65`).
- 2026-11-28 23:23: SLM5 (`LFM2.5-1.2B-Instruct`, Iter 2 on D3-clean) succeeded at `0.9157` (+0.0229 over SLM1 `0.8928`; `respond_2turn` `0.790 -> 0.838`, `Love & Family` `0.750 -> 0.975`, `118/118` valid 8-phrase JSON). Exported to `models/speak-aac-1.2b-iter2-Q4_K_M.gguf` (697 MB) and `Q8_0` (1.2 GB). Verified `Q4_K_M` locally across all 118 test rows: `118/118 (100%)` valid unique 8-phrase JSON, `946 ms` avg (`82.3 tok/s`). Companion `350M` (`SLM2`, `0.8441`) exported to `models/speak-aac-350m-iter1-Q8_0.gguf` (362 MB): `118/118 (100%)` valid unique 8-phrase JSON, `423 ms` avg (`175.5 tok/s`). Phase 4 & local GGUF verification complete before midnight.
