#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Makes the signing key of the Vera apt repository (one time, see docs/RELEASING.md).
#
#   packaging/apt/gen-key.sh [DIR]      (default ~/.config/vera-apt)
#
# Writes DIR/vera-archive-key.asc (PRIVATE, mode 600: it only ever goes into the GitHub secret
# VERA_APT_KEY, never into git) and DIR/vera-archive-keyring.asc, the public part, which is
# committed next to this script and installed on every phone by vera-archive-keyring.
set -eu

dir=${1:-$HOME/.config/vera-apt}
here=$(cd "$(dirname "$0")" && pwd)
[ ! -e "$dir/vera-archive-key.asc" ] || { echo "$dir/vera-archive-key.asc exists: refusing to overwrite" >&2; exit 1; }

umask 077
mkdir -p "$dir"
# A key ring of its own: nothing of the user's is touched, and nothing is left in it. The path
# must be short, gpg-agent puts a socket there.
GNUPGHOME=$(mktemp -d /tmp/vera-key.XXXXXX)
export GNUPGHOME
trap 'gpgconf --kill all 2>/dev/null || true; rm -rf "$GNUPGHOME"' EXIT

# No passphrase (CI signs unattended), no expiry (phones that were off for years must still
# accept updates), no e-mail address.
gpg --batch --quiet --generate-key <<'KEY'
%no-protection
Key-Type: RSA
Key-Length: 4096
Key-Usage: sign
Name-Real: Vera apt repository
Expire-Date: 0
%commit
KEY
gpg --batch --armor --export-secret-keys > "$dir/vera-archive-key.asc"
gpg --batch --armor --export > "$dir/vera-archive-keyring.asc"
chmod 644 "$dir/vera-archive-keyring.asc"

echo "private: $dir/vera-archive-key.asc"
echo "public:  $dir/vera-archive-keyring.asc"
echo "next: gh secret set VERA_APT_KEY < $dir/vera-archive-key.asc"
echo "      cp $dir/vera-archive-keyring.asc $here/ and commit it"
