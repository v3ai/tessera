#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Makes the signed Vera apt repository from built packages, ready for GitHub Pages.
#
#   packaging/apt/publish.sh [--debs DIR] [--out DIR] [--key FILE] [--pubkey FILE]
#
#   --debs DIR     the .deb files, searched recursively (default out/deb)
#   --out DIR      result, replaced (default out/apt): pool/, dists/resolute/, the public key and
#                  an index.html. Serve it at the address in vera.sources.
#   --key FILE     private signing key (default: the contents of $VERA_APT_KEY; it is only
#                  imported into a temporary key ring, never printed or kept)
#   --pubkey FILE  the key phones have (default vera-archive-keyring.asc next to this script);
#                  the result must verify against it
#
# Left out: vera-firmware-* (proprietary, and it never changes; it is in the images) and debug
# symbols. Needs apt-utils, dpkg, gpg and xz-utils; runs as any user on any Debian or Ubuntu.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
debs=$root/out/deb
out=$root/out/apt
key=
pubkey=$here/vera-archive-keyring.asc
suite=resolute

die() { echo "publish.sh: $*" >&2; exit 1; }
while [ $# -gt 0 ]; do
	case "$1" in
	--debs) debs=$2; shift 2 ;;
	--out) out=$2; shift 2 ;;
	--key) key=$2; shift 2 ;;
	--pubkey) pubkey=$2; shift 2 ;;
	*) die "unknown argument: $1" ;;
	esac
done
[ -d "$debs" ] || die "no directory $debs"
[ -r "$pubkey" ] || die "no public key $pubkey (packaging/apt/gen-key.sh)"
pubkey=$(cd "$(dirname "$pubkey")" && pwd)/$(basename "$pubkey")
[ -n "$key" ] || [ -n "${VERA_APT_KEY:-}" ] || die "no signing key: set VERA_APT_KEY or --key"

# One key ring with the private key, one with only the public key, for the check at the end.
# The paths must be short: gpg-agent puts a socket there.
umask 077
signing=$(mktemp -d /tmp/vera-sign.XXXXXX)
checking=$(mktemp -d /tmp/vera-check.XXXXXX)
trap 'GNUPGHOME=$signing gpgconf --kill all 2>/dev/null || true; rm -rf "$signing" "$checking"' EXIT
if [ -n "$key" ]; then
	GNUPGHOME=$signing gpg --batch --quiet --import "$key"
else
	printf '%s\n' "$VERA_APT_KEY" | GNUPGHOME=$signing gpg --batch --quiet --import
fi
GNUPGHOME=$checking gpg --batch --quiet --import "$pubkey"
umask 022

fingerprint() { GNUPGHOME=$1 gpg --batch --with-colons "$2" | awk -F: '$1 == "fpr" { print $10; exit }'; }
fpr=$(fingerprint "$signing" --list-secret-keys)
[ -n "$fpr" ] || die "the signing key has no private part"
[ "$fpr" = "$(fingerprint "$checking" --list-keys)" ] || die "the signing key does not belong to $pubkey"

rm -rf "$out"
mkdir -p "$out"
out=$(cd "$out" && pwd)
find "$debs" -type f -name '*.deb' ! -name 'vera-firmware-*' ! -name '*-dbgsym_*' | sort > "$checking/list"
[ -s "$checking/list" ] || die "no packages in $debs"
while read -r deb; do
	name=$(dpkg-deb -f "$deb" Package)
	# A phone has the firmware of its image forever, so nothing may ask for an exact version.
	if dpkg-deb -f "$deb" Depends | grep -Eq 'vera-firmware-[^,(]*\([<=>]'; then
		die "$name depends on a certain version of a firmware package, which is not published"
	fi
	dir=$out/pool/main/$(echo "$name" | cut -c1)/$name
	mkdir -p "$dir"
	file=$dir/$(basename "$deb")
	[ ! -e "$file" ] || die "twice in $debs: $(basename "$deb")"
	cp "$deb" "$file"
done < "$checking/list"

cd "$out"
bin=dists/$suite/main/binary-arm64
mkdir -p "$bin"
apt-ftparchive packages pool > "$bin/Packages"
gzip -9nk "$bin/Packages"
xz -9k "$bin/Packages"

apt-ftparchive \
	-o APT::FTPArchive::Release::Origin=Vera \
	-o APT::FTPArchive::Release::Label=Vera \
	-o APT::FTPArchive::Release::Suite=$suite \
	-o APT::FTPArchive::Release::Codename=$suite \
	-o APT::FTPArchive::Release::Architectures=arm64 \
	-o APT::FTPArchive::Release::Components=main \
	-o APT::FTPArchive::Release::Description="Vera for phones" \
	-o APT::FTPArchive::Release::Acquire-By-Hash=yes \
	-o APT::FTPArchive::MD5=false -o APT::FTPArchive::SHA1=false \
	release "dists/$suite" > "$checking/Release"
mv "$checking/Release" "dists/$suite/Release"

# Acquire-By-Hash: a phone that has the new Release file never gets an old package list from a
# web cache, because it asks for the list by its checksum.
for file in "$bin"/Packages*; do
	for sum in sha256 sha512; do
		dir=$bin/by-hash/$(echo $sum | tr a-z A-Z)
		mkdir -p "$dir"
		cp "$file" "$dir/$(${sum}sum "$file" | cut -d' ' -f1)"
	done
done

sign() { GNUPGHOME=$signing gpg --batch --yes --quiet --local-user "$fpr" --digest-algo SHA512 "$@"; }
sign --clearsign --output "dists/$suite/InRelease" "dists/$suite/Release"
sign --armor --detach-sign --output "dists/$suite/Release.gpg" "dists/$suite/Release"
cp "$pubkey" vera-archive-keyring.asc
chmod -R a+rX .

check() { GNUPGHOME=$checking gpg --batch --quiet --trust-model always --verify "$@"; }
check "dists/$suite/InRelease" || die "InRelease does not verify"
check "dists/$suite/Release.gpg" "dists/$suite/Release" || die "Release.gpg does not verify"

cat > index.html <<'HTML'
<!DOCTYPE html><html lang="en"><meta charset="utf-8"><title>Vera apt repository</title>
<p>Signed apt repository for phones running Vera (Ubuntu 26.04, arm64). Not for browsing: the
phones have it set up; <code>sudo apt update &amp;&amp; sudo apt full-upgrade</code> installs
updates. Public key: <a href="vera-archive-keyring.asc">vera-archive-keyring.asc</a>.</p>
HTML

size=$(du -sm . | cut -f1)
[ "$size" -lt 900 ] || echo "publish.sh: warning: $size MB, a GitHub Pages site may have 1 GB" >&2
echo "published $(grep -c '^Package: ' "$bin/Packages") packages to $out ($size MB)"
