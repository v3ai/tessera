#!/bin/sh
# Lay the pinned model files out as they are installed (models/<model>/...): the
# tarballs are unpacked by hand, since each holds more than the voice assistant uses.
# Run by debian/rules in the source directory.
set -eu

k=sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01
v=vits-piper-en_US-ljspeech-medium-int8
mkdir -p x models/asr-zipformer-en models/kws-zipformer-en models/tts-piper-en

tar -C x -xjf $k.tar.bz2 --wildcards '*/encoder-*.int8.onnx' '*/joiner-*.int8.onnx' \
	'*/decoder-*chunk-16-left-64.onnx' '*/tokens.txt' '*/README.md'
tar -C x -xjf $v.tar.bz2 --wildcards '*/en_US-ljspeech-medium.onnx' '*/tokens.txt' '*/MODEL_CARD'

e=encoder-epoch-99-avg-1-chunk-16-left-64.int8.onnx
d=decoder-epoch-99-avg-1-chunk-16-left-64.onnx
j=joiner-epoch-99-avg-1-chunk-16-left-64.int8.onnx
cp asr-encoder.int8.onnx models/asr-zipformer-en/$e
cp asr-decoder.onnx models/asr-zipformer-en/$d
cp asr-joiner.int8.onnx models/asr-zipformer-en/$j
cp asr-tokens.txt models/asr-zipformer-en/tokens.txt

cp x/$k/encoder-*.int8.onnx x/$k/joiner-*.int8.onnx x/$k/decoder-*.onnx \
	x/$k/tokens.txt x/$k/README.md models/kws-zipformer-en/
cp kws-keywords.txt models/kws-zipformer-en/keywords.txt

cp x/$v/en_US-ljspeech-medium.onnx x/$v/tokens.txt x/$v/MODEL_CARD models/tts-piper-en/
rm -rf x
