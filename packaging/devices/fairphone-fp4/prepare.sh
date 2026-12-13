#!/bin/sh
# Unpacks the downloads: firmware/, pil-squasher/ and alsa-ucm-conf/.
set -eu
for name in firmware pil-squasher alsa-ucm-conf; do
	mkdir "$name"
	tar -xzf "$name.tar.gz" -C "$name" --strip-components=1
done
