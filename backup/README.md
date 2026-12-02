# Backup: archived fine-tunes (not part of the deployed app)

The hackathon build of Speak uses **one AI partner: NVIDIA Nemotron via Nebius Token Factory**
(`nvidia/Nemotron-3_5-Lightning`, cloud). Everything in this folder is kept for reference and
future work. None of it ships in the iPhone app or runs in the backend by default.

| Folder | What it is | Status |
|---|---|---|
| `distil-labs-lfm2.5-finetune/` | distil labs pipeline that fine-tuned **LFM2.5-1.2B** on the AAC phrase task (2,245 synthetic rows, 118 held-out test rows). Score: 91.6% (judge: GLM-5.3) | Archived. Was the on-device model |
| `on-device-lfm2.5/` | `OnDeviceLLMService.swift` (llama.cpp on iPhone) + the Xcode project file that still bundles the 697 MB GGUF and `llama.xcframework` | Disabled. The service stays in `ios/` but only compiles with the `SPEAK_ON_DEVICE_LLM` flag |
| `nemotron-bolt-e4b-lora/` | LoRA fine-tune of **NVIDIA Nemotron 3.5 Bolt E4B** (MLX 4-bit) on the same 2,245 AAC rows, trained locally on an Apple M4 | Experimental. Not deployed |

## Nemotron Bolt E4B LoRA (`nemotron-bolt-e4b-lora/`)

- Base model: `lmstudio-community/NVIDIA-Nemotron-3.5-Bolt-E4B-MLX-4bit` (open weights from `nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16`)
- Data: `../backup/distil-labs-lfm2.5-finetune/datasets/d3-clean/train.jsonl` (2,145 train / 100 validation split, seed 7)
- Recipe (`lora_v2.yaml`): LoRA rank 8 on 16 layers, prompt masked, batch 4, 150 steps (~0.28 epoch),
  lr 1e-4 with 10-step warm-up and cosine decay, gradient checkpointing. ~16 s/step on a 16 GB M4.
- First attempt at lr 2e-4 without warm-up diverged after step 20 (loss 2.0 → 4.1) and was stopped.
- Log: `train_v2.log`. Adapter weights: `adapters/` (when present).
- Reproduce: `./train.sh` (or `mlx_lm.lora --config lora_v2.yaml`), serve with `./serve.sh`,
  score with `python eval_aac.py gen --base-url http://127.0.0.1:8090/v1 --model default --out results/ft.jsonl`.

### Results (118 held-out rows, same judge for all: Nemotron 3 Ultra on Nebius, original rubric)

| Model | Valid 8-phrase JSON | Judge score | Latency |
|---|---|---|---|
| **Nemotron 3.5 Lightning, cloud (Nebius), deployed** | 113/118 (95.8%)* | **0.615** | **636 ms** avg |
| Nemotron 3.5 Bolt E4B + our LoRA, local (M4) | **118/118 (100%)** | 0.602 | 3,205 ms avg |
| LFM2.5-1.2B distil labs fine-tune (archived) | 118/118 (100%) | 0.493 | 946 ms (M4) |

\* The backend repairs or tops up every reply to exactly 8 phrases, so users never see an invalid reply.
Ultra grades much more harshly than the GLM-5.3 judge used in the distil labs run (which gave the LFM 91.6%).
The base Bolt E4B (without LoRA) was not scored, so the LoRA's own gain is unmeasured. Raw files: `results/`.

Why it is not deployed: the model needs ~4–6 GB of memory, which is too much to run comfortably next to
eye tracking on an iPhone. Serving it from a laptop adds a dependency without beating the cloud model
on speed. Next step: host the fine-tune on Nebius, or distil it into a phone-sized Nemotron.

## Re-enable the on-device LFM2.5 (offline mode)

1. Restore `ios/SpeakAAC.xcodeproj/project.pbxproj` from `on-device-lfm2.5/project.pbxproj.with-on-device-llm`
   (or re-add the GGUF to *Copy Bundle Resources* and `llama.xcframework` to *Frameworks* + *Embed Frameworks*).
2. Add `SPEAK_ON_DEVICE_LLM` to *Active Compilation Conditions* (`SWIFT_ACTIVE_COMPILATION_CONDITIONS`).
3. Put `speak-aac-1.2b-iter2-Q4_K_M.gguf` in `ios/SpeakAAC/Models/` and `llama.xcframework` in `Frameworks/build-apple/`
   (both are git-ignored because of their size).
4. Backend: set `ENABLE_LEGACY_PARTNERS=true` to re-enable the local LFM2.5 + Gemini fallbacks.
