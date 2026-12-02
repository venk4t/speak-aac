#!/usr/bin/env bash
# Serves the fine-tuned NVIDIA Nemotron 3.5 Bolt E4B (LoRA on the Speak AAC dataset) on Apple Silicon via MLX.
# Same port/API as start_llama.sh, so the backend's local engine needs no code change.
# In backend/.env set: LOCAL_SLM_MODEL_NAME=speak-aac-nemotron-3.5-bolt-e4b-lora
set -euo pipefail
FT_DIR="${NEMOTRON_FT_DIR:-$HOME/speak-nemotron-ft}"
PORT="${LLAMA_PORT:-8089}"
exec "$FT_DIR/.venv/bin/mlx_lm.server" \
  --model "$FT_DIR/base-mlx4" \
  --adapter-path "${ADAPTER_PATH:-$FT_DIR/adapters}" \
  --host 127.0.0.1 --port "$PORT" \
  --temp 0.2
