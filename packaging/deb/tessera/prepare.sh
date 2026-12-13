#!/bin/sh
# The repository itself is the source: copy it next to debian/ and the downloaded models.
# Current directory: the work directory; VERA_ROOT: the repository root.
set -eu
tar -C "$VERA_ROOT" --exclude=./.git --exclude=./out --exclude=./build -cf - . | tar -xf -
