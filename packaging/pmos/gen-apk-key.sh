#!/bin/sh
# Generate the Vera apk signing key pair (one-time, see docs/RELEASING.md).
#
#   packaging/pmos/gen-apk-key.sh [DIR]      (default ~/.config/vera-apk)
#
# Writes DIR/vera-release.rsa (PRIVATE, mode 600: only ever goes into the GitHub secret
# VERA_APK_KEY, never into git) and DIR/vera-release.rsa.pub, which is committed as
# packaging/pmos/postmarketos-ui-tessera/vera-release.rsa.pub. apk matches a signed index to
# the key in /etc/apk/keys by file name, so the name is part of the format: keep it.
set -eu
dir="${1:-$HOME/.config/vera-apk}"
name=vera-release
[ ! -e "$dir/$name.rsa" ] || { echo "$dir/$name.rsa exists: refusing to overwrite" >&2; exit 1; }
mkdir -p "$dir"
chmod 700 "$dir"
umask 077
openssl genrsa -out "$dir/$name.rsa" 4096 2>/dev/null
openssl rsa -in "$dir/$name.rsa" -pubout -out "$dir/$name.rsa.pub" 2>/dev/null
chmod 644 "$dir/$name.rsa.pub"
echo "private: $dir/$name.rsa"
echo "public:  $dir/$name.rsa.pub"
echo "next: gh secret set VERA_APK_KEY < $dir/$name.rsa"
echo "      cp $dir/$name.rsa.pub $(dirname "$0")/postmarketos-ui-tessera/ and commit it"
