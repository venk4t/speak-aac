#!/usr/bin/env bash
# LoRA fine-tune of NVIDIA Nemotron 3.5 Bolt E4B (MLX 4-bit) on the Speak AAC dataset, on-device (Apple M4).
# Usage: ./train.sh [ITERS]   (checkpoints every 50 iters -> can stop anytime and serve the latest)
set -euo pipefail
cd "$(dirname "$0")"
ITERS="${1:-540}"
.venv/bin/mlx_lm.lora \
  --model base-mlx4 \
  --train --data data \
  --fine-tune-type lora --num-layers 16 \
  --mask-prompt \
  --batch-size 4 --grad-accumulation-steps 1 \
  --learning-rate 1e-4 \
  --iters "$ITERS" \
  --max-seq-length 640 \
  --steps-per-report 10 --steps-per-eval 100 --val-batches 10 \
  --save-every 50 \
  --adapter-path adapters \
  --grad-checkpoint \
  --seed 7
