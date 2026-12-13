#!/bin/sh
# Unpack xwayland-satellite into the work directory. The Rust crates are fetched (locked to
# Cargo.lock) by debian/rules, where cargo is installed.
set -eu
tar -xzf xwayland-satellite-0.8.3.tar.gz --strip-components=1
