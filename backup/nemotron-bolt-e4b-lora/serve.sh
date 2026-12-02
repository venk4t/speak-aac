#!/usr/bin/env bash
# OpenAI-compatible server for the fine-tuned Nemotron (base + LoRA adapter) on :8090
set -euo pipefail
cd "$(dirname "$0")"
ADAPTER="${ADAPTER:-adapters}"
exec .venv/bin/mlx_lm.server --model base-mlx4 --adapter-path "$ADAPTER" --host 0.0.0.0 --port "${PORT:-8090}"
