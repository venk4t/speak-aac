#!/usr/bin/env bash
set -euo pipefail

# Starts the local fine-tuned LFM2.5 GGUF model via llama-server on Apple Silicon.
# Override MODEL_PATH to hot-swap iter2 GGUF once training completes!
ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
LLAMA_BIN="${LLAMA_SERVER_BIN:-$ROOT_DIR/speak-aac/tools/llama-bin/llama-b11669/llama-server}"
MODEL_PATH="${MODEL_PATH:-$ROOT_DIR/speak-aac/models/speak-aac-1.2b-iter2-Q4_K_M.gguf}"
PORT="${LLAMA_PORT:-8089}"

if [[ ! -x "$LLAMA_BIN" ]]; then
  echo "llama-server not found at: $LLAMA_BIN" >&2
  exit 1
fi

if [[ ! -f "$MODEL_PATH" ]]; then
  echo "GGUF model not found at: $MODEL_PATH" >&2
  exit 1
fi

echo "Starting Speak AAC local SLM server on http://127.0.0.1:$PORT"
echo "Model: $MODEL_PATH"
exec "$LLAMA_BIN" -m "$MODEL_PATH" --jinja --host 127.0.0.1 --port "$PORT" -ngl 99 -c 2048
