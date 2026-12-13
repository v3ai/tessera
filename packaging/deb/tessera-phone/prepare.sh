#!/bin/sh
# The key, source and pin of the Vera apt repository are kept in packaging/apt, next to the
# script that publishes it. Current directory: the work directory; VERA_ROOT: the repository root.
set -eu
mkdir apt
cp "$VERA_ROOT/packaging/apt/vera.sources" "$VERA_ROOT/packaging/apt/vera.pref" \
	"$VERA_ROOT/packaging/apt/vera-archive-keyring.asc" apt/
