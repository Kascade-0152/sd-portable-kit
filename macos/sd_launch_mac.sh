#!/usr/bin/env bash
# Stable Diffusion - Portable Kit (macOS / Apple Silicon, M1-M6)
#   Engine: stable-diffusion.cpp   Backends: metal (Apple GPU, recommended) | cpu
#   (OpenVINO is Intel-only -> not available on Apple Silicon. Vulkan not needed, Metal is native.)
#
# Interactive menu:
#   bash macos/sd_launch_mac.sh
# Command line:
#   bash macos/sd_launch_mac.sh <model> <metal|cpu> "prompt" [W] [H] [steps] [seed] [count]
#   <model> = filename in models/ or a full path
#   e.g. bash macos/sd_launch_mac.sh animagine-xl-4.0-opt.safetensors metal "1girl, smile" 1024 1024 28 42 1
#
# LoRA: put diffusers/kohya LoRA files in loras/ and write <lora:name:0.8> in the prompt.
# Extra sd.cpp flags: SD_EXTRA_ARGS="--diffusion-fa" bash macos/sd_launch_mac.sh ...
# Disable VAE tiling: SD_NO_VAE_TILING=1 ...
set -euo pipefail
cd "$(dirname "$0")/.."

BIN="${SD_CPP_DIR:-bin/mac}"
SD_CLI="$BIN/sd-cli"
if [ ! -x "$SD_CLI" ]; then
  echo "[ERROR] $SD_CLI not found. Run first:  bash macos/get_sdcpp_macos.sh"
  exit 1
fi

MODELS=()
while IFS= read -r line; do
  if [ -n "$line" ]; then MODELS+=("$line"); fi
done < <(find models -maxdepth 1 -type f \( -name '*.safetensors' -o -name '*.gguf' -o -name '*.ckpt' \) 2>/dev/null | sort)
if [ "${#MODELS[@]}" -eq 0 ]; then
  echo "[ERROR] No model files in models/ (.safetensors / .gguf). See README (or use your own checkpoints)."
  exit 1
fi

detect_family() {
  # SDXL heuristic: name or size (>4GB)
  local f n s
  f="$1"
  n="$(basename "$f" | tr '[:upper:]' '[:lower:]')"
  s="$(wc -c < "$f" | tr -d ' ')"
  case "$n" in
    *xl*|*illustrious*|*wai*|*animagine*|*pony*|*noob*|*sd3*|*flux*) echo "sdxl" ;;
    *) if [ "${s:-0}" -gt 4000000000 ]; then echo "sdxl"; else echo "sd15"; fi ;;
  esac
}

if [ $# -eq 0 ]; then
  echo "============================================================"
  echo "  Stable Diffusion - Portable Kit  (macOS / Apple Silicon)"
  echo "  Engine: stable-diffusion.cpp   [Metal GPU / CPU]"
  echo "============================================================"
  i=1
  for m in "${MODELS[@]}"; do
    echo "  [$i] $(basename "$m")  ($(du -h "$m" | cut -f1))"
    i=$((i+1))
  done
  echo "  [0] Exit"
  echo
  read -r -p "Choose model [1]: " MC; MC="${MC:-1}"
  [ "$MC" = "0" ] && exit 0
  case "$MC" in ''|*[!0-9]*) echo "bad choice"; exit 1 ;; esac
  MODEL="${MODELS[$((MC-1))]:-}"
  [ -n "$MODEL" ] || { echo "bad choice"; exit 1; }

  echo
  echo "  Backend:"
  echo "    [1] Metal GPU  (Apple GPU, recommended)"
  echo "    [2] CPU        (slow fallback)"
  read -r -p "Choose backend [1]: " BE; BE="${BE:-1}"
  BACKEND="metal"
  [ "$BE" = "2" ] && BACKEND="cpu"

  echo
  read -r -p "Prompt: " PROMPT
  [ -n "$PROMPT" ] || PROMPT="anime screenshot style, high quality"

  FAMILY="$(detect_family "$MODEL")"
  if [ "$FAMILY" = "sdxl" ]; then DEF_W=1024; DEF_H=1024; DEF_STEPS=28; else DEF_W=512; DEF_H=512; DEF_STEPS=20; fi
  read -r -p "Width [$DEF_W]: " W; W="${W:-$DEF_W}"
  read -r -p "Height [$DEF_H]: " H; H="${H:-$DEF_H}"
  read -r -p "Steps [$DEF_STEPS]: " STEPS; STEPS="${STEPS:-$DEF_STEPS}"
  read -r -p "Seed (empty = random): " SEED; SEED="${SEED:--1}"
  read -r -p "How many images [1]: " COUNT; COUNT="${COUNT:-1}"
else
  MODEL="$1"; BACKEND="${2:-metal}"; PROMPT="${3:-anime screenshot style, high quality}"
  W="${4:-}"; H="${5:-}"; STEPS="${6:-}"; SEED="${7:--1}"; COUNT="${8:-1}"
  if [ -f "models/$MODEL" ]; then MODEL="models/$MODEL"; fi
  if [ ! -f "$MODEL" ]; then echo "[ERROR] model not found: $MODEL"; exit 1; fi
  FAMILY="$(detect_family "$MODEL")"
  if [ -z "$W" ]; then [ "$FAMILY" = "sdxl" ] && W=1024 || W=512; fi
  if [ -z "$H" ]; then [ "$FAMILY" = "sdxl" ] && H=1024 || H=512; fi
  if [ -z "$STEPS" ]; then [ "$FAMILY" = "sdxl" ] && STEPS=28 || STEPS=20; fi
fi

if [ "$BACKEND" != "metal" ] && [ "$BACKEND" != "cpu" ]; then
  echo "[ERROR] backend must be metal or cpu (got: $BACKEND)"; exit 1
fi

OUTDIR="output/mac_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$OUTDIR"

ARGS=(-m "$MODEL" -p "$PROMPT" -n "blurry, low quality, watermark, text, deformed"
      --steps "$STEPS" --cfg-scale 7 -W "$W" -H "$H" -s "$SEED" -b "$COUNT"
      -o "$OUTDIR/img_%03d.png" --backend "$BACKEND" --vae-tiling)

if [ "$FAMILY" = "sdxl" ] && [ -f "models/sdxl_vae-fp16-fix.safetensors" ]; then
  ARGS+=(--vae "models/sdxl_vae-fp16-fix.safetensors")
fi
if [ -d loras ] && [ -n "$(ls -A loras 2>/dev/null || true)" ]; then
  ARGS+=(--lora-model-dir loras)
fi
if [ -n "${SD_NO_VAE_TILING:-}" ]; then
  ARGS2=(); for a in "${ARGS[@]}"; do [ "$a" = "--vae-tiling" ] || ARGS2+=("$a"); done; ARGS=("${ARGS2[@]}")
fi
if [ -n "${SD_EXTRA_ARGS:-}" ]; then
  # shellcheck disable=SC2206
  ARGS+=($SD_EXTRA_ARGS)
fi

echo "------------------------------------------------------------"
echo " Model   : $MODEL  ($FAMILY)"
echo " Backend : $BACKEND   Size: ${W}x${H}   Steps: $STEPS   Seed: $SEED   Count: $COUNT"
echo " Prompt  : $PROMPT"
echo " Save to : $OUTDIR"
echo "------------------------------------------------------------"
"$SD_CLI" "${ARGS[@]}"

echo
echo "DONE. image(s) saved to: $OUTDIR"
if [ -z "${SD_NO_OPEN:-}" ]; then
  open "$OUTDIR" 2>/dev/null || true
fi
