#!/bin/sh
# Unpack sherpa-onnx into the work directory. The C++ dependencies its cmake fetches at
# configure time are pinned in sources and stay here: cmake looks for them in the source
# directory first, so the build needs no network.
set -eu
tar -xzf sherpa-onnx-2.0.3.tar.gz --strip-components=1
