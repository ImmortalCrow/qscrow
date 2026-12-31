#!/usr/bin/env bash
# Install onnxruntime into qscrow's Python venv and download MobileSAM (~33 MB total)
# for instant click-to-peel object detection & razor-sharp cutouts in Lite Peel.
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"
VENV_PY="$STATE_DIR/.venv/bin/python"
MODELS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/qscrow/peel/models"
ENCODER="$MODELS_DIR/encoder.onnx"
DECODER="$MODELS_DIR/decoder.onnx"
RMBG="$MODELS_DIR/rmbg14.onnx"

ENCODER_URL="https://huggingface.co/Acly/MobileSAM/resolve/0d3b403339b4674a82493d5e97964dd78089ddc8/mobile_sam_image_encoder.onnx"
ENCODER_SHA="580f5fb648ea1062c0aabc26217aed56921985f03f0cbbd852bba81d760cc749"
DECODER_URL="https://raw.githubusercontent.com/diegoMalagrida/pocket-dots/main/home/.local/lib/peel/decoder.onnx"
RMBG_URL="https://huggingface.co/briaai/RMBG-1.4/resolve/main/onnx/model_quantized.onnx"

mkdir -p "$MODELS_DIR"

if [ ! -x "$VENV_PY" ]; then
    echo "peel: creating Python venv at $STATE_DIR/.venv ..."
    uv venv -q --python 3.12 "$STATE_DIR/.venv"
fi

if ! "$VENV_PY" -c "import cv2, numpy, onnxruntime" >/dev/null 2>&1; then
    echo "peel: installing numpy, opencv-python-headless, onnxruntime ..."
    uv pip install -q --python "$VENV_PY" numpy opencv-python-headless pillow onnxruntime
fi

check_sha() {
    printf '%s  %s\n' "$1" "$2" | sha256sum -c --status 2>/dev/null
}

if ! check_sha "$ENCODER_SHA" "$ENCODER"; then
    echo "peel: downloading MobileSAM encoder (28 MB)..."
    curl -fsSL --retry 2 -o "$ENCODER.part" "$ENCODER_URL"
    check_sha "$ENCODER_SHA" "$ENCODER.part"
    mv -f "$ENCODER.part" "$ENCODER"
fi

if [ ! -s "$DECODER" ]; then
    echo "peel: downloading MobileSAM 8-bit decoder (4.8 MB)..."
    curl -fsSL --retry 2 -o "$DECODER.part" "$DECODER_URL"
    mv -f "$DECODER.part" "$DECODER"
fi

if [ ! -s "$RMBG" ]; then
    echo "peel: downloading RMBG-1.4 quantized character model (42 MB)..."
    curl -fsSL --retry 2 -o "$RMBG.part" "$RMBG_URL"
    mv -f "$RMBG.part" "$RMBG"
fi

"$VENV_PY" -c "import onnxruntime as ort; ort.InferenceSession('$DECODER', providers=['CPUExecutionProvider']); ort.InferenceSession('$RMBG', providers=['CPUExecutionProvider']); print('peel: MobileSAM + RMBG-1.4 models ready!')"
