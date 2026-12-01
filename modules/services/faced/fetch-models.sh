#!/bin/sh
# Download the face unlock models for development (docs/specs/biometrics.md 2.2).
#
#   modules/services/faced/fetch-models.sh [dest-dir]      (default: build/face-models)
#   TESSERA_FACE_MODELS=build/face-models build/bin/tessera-faced --self-test
#
# The files come from the OpenCV model zoo mirror on the Hugging Face hub and are checked against the
# sha256 sums in the spec; a mismatch deletes the file. Packaging pins REV to a full commit hash
# (never "main") and ships both LICENSE files.
set -eu

dest="${1:-build/face-models}"
rev_yunet="${TESSERA_YUNET_REV:-main}"
rev_sface="${TESSERA_SFACE_REV:-main}"
mkdir -p "$dest"

fetch() {
    url="$1" file="$2" sum="$3"
    out="$dest/$file"
    if [ -f "$out" ] && echo "$sum  $out" | sha256sum -c - >/dev/null 2>&1; then
        echo "ok      $file"
        return 0
    fi
    echo "fetch   $file"
    curl -fsSL --proto '=https' -o "$out.part" "$url"
    if echo "$sum  $out.part" | sha256sum -c - >/dev/null 2>&1; then
        mv "$out.part" "$out"
        echo "ok      $file"
    else
        rm -f "$out.part"
        echo "sha256 mismatch for $file" >&2
        return 1
    fi
}

fetch "https://huggingface.co/opencv/face_detection_yunet/resolve/$rev_yunet/face_detection_yunet_2023mar.onnx" \
    face_detection_yunet_2023mar.onnx \
    8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4
fetch "https://huggingface.co/opencv/face_recognition_sface/resolve/$rev_sface/face_recognition_sface_2021dec.onnx" \
    face_recognition_sface_2021dec.onnx \
    0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79
curl -fsSL --proto '=https' -o "$dest/LICENSE-yunet" \
    "https://huggingface.co/opencv/face_detection_yunet/resolve/$rev_yunet/LICENSE" || true
curl -fsSL --proto '=https' -o "$dest/LICENSE-sface" \
    "https://huggingface.co/opencv/face_recognition_sface/resolve/$rev_sface/LICENSE" || true
echo "models in $dest"
