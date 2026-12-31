#!/bin/sh
# Gets the pinned TinyASR source and models into vendor/.
set -eu
cd "$(dirname "$0")"
CODE=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
MODELS=https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models
mkdir -p vendor/models
echo "Downloading TinyASR (about 36 MB)"

if [ ! -d vendor/tinyasr ]; then
  tmp=vendor/tinyasr.tmp
  rm -rf "$tmp"
  # The repository also holds 1 GB of models for other languages; leave them out.
  git clone -q --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$tmp"
  git -C "$tmp" sparse-checkout set --no-cone '/src/' '/include/' '/Cargo.toml' '/README.md' '/LICENSE'
  git -C "$tmp" checkout -q "$CODE"
  mv "$tmp" vendor/tinyasr
fi

get() {
  [ -f "vendor/models/$1" ] && return
  curl -fL -sS -o "vendor/models/$1.gz" "$MODELS/$1.gz"
  echo "$2  vendor/models/$1.gz" | shasum -a 256 -c - >/dev/null
  gunzip "vendor/models/$1.gz"
}
get en-ru-uk.tzf 5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53 & asr=$!
get silero_vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13 & vad=$!
get tinypar.tpar cc84c450dd4e4fd84932e09f1e4154cced22ce2026a2e949d26ceeca072a4d50 & par=$!
wait $asr; wait $vad; wait $par
