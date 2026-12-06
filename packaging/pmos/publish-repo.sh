#!/bin/sh
# Build the signed Vera apk repository from built packages, ready for GitHub Pages.
#
#   packaging/pmos/publish-repo.sh [--packages DIR] [--out DIR] [--key FILE]
#
#   --packages DIR  pmbootstrap's packages dir (default: <pmbootstrap work>/packages). The
#                   aarch64 dir of its channel (systemd-edge, else edge) is used.
#   --out DIR       result (default repo/): DIR/aarch64/*.apk + APKINDEX.tar.gz (signed),
#                   DIR/vera-release.rsa.pub, DIR/index.html. Serve DIR at the repo URL
#                   (_repo_url in postmarketos-ui-tessera/APKBUILD); apk adds /aarch64.
#   --key FILE      private signing key (default: $VERA_APK_KEY_FILE, else the contents of
#                   $VERA_APK_KEY written to a temporary 0600 file; never printed or kept)
#
# Only Vera's own packages are published (tessera*, postmarketos-ui-tessera*, sherpa-onnx*),
# the newest version of each; everything else comes from the postmarketOS/Alpine mirrors.
# The apks must already be signed with the same key (CI builds them with it: .github/workflows/
# images.yml); this script checks that with apk-verify-sig.py (openssl; `apk verify` gives
# different answers per apk-tools version) and refuses otherwise, because a device only
# installs packages signed by a key in /etc/apk/keys. The index is built and signed
# like pmbootstrap does it (`apk index`, `abuild-sign`) inside Alpine: native tools when present
# (running on Alpine), else a docker/podman alpine:edge container.
#
# Not run here: GitHub Pages publishing itself (the workflow does it).
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
pkgs=""
out="repo"
key="${VERA_APK_KEY_FILE:-}"
pubkey="$here/postmarketos-ui-tessera/vera-release.rsa.pub"
keyname=vera-release

while [ $# -gt 0 ]; do
    case "$1" in
        --packages) pkgs="$2"; shift 2 ;;
        --out) out="$2"; shift 2 ;;
        --key) key="$2"; shift 2 ;;
        -h|--help) sed -n '2,/^set -eu/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
        *) echo "publish-repo: unknown argument $1" >&2; exit 1 ;;
    esac
done
die() { echo "publish-repo: $*" >&2; exit 1; }

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
if [ -z "$key" ]; then
    [ -n "${VERA_APK_KEY:-}" ] || die "no signing key: set VERA_APK_KEY (PEM text), VERA_APK_KEY_FILE or --key"
    umask 077
    printf '%s\n' "$VERA_APK_KEY" > "$tmpdir/$keyname.rsa"
    key="$tmpdir/$keyname.rsa"
fi
[ -r "$key" ] || die "cannot read key $key"
[ -r "$pubkey" ] || die "public key $pubkey missing (packaging/pmos/gen-apk-key.sh)"
# The signature names the key by file name: it must be vera-release.rsa (apk looks for
# /etc/apk/keys/vera-release.rsa.pub). Copy to a file of that name.
if [ "$(basename "$key")" != "$keyname.rsa" ]; then
    umask 077
    cp "$key" "$tmpdir/$keyname.rsa"
    key="$tmpdir/$keyname.rsa"
fi
# The private key must belong to the committed public key.
if command -v openssl >/dev/null 2>&1; then
    a="$(openssl rsa -in "$key" -pubout 2>/dev/null | sha256sum)"
    b="$(openssl rsa -pubin -in "$pubkey" -pubout 2>/dev/null | sha256sum)"
    [ "$a" = "$b" ] || die "the signing key does not match $pubkey"
fi

if [ -z "$pkgs" ]; then
    pkgs="$(${PMBOOTSTRAP:-pmbootstrap} config work)/packages"
fi
src=""
for c in systemd-edge edge; do
    [ -d "$pkgs/$c/aarch64" ] && { src="$pkgs/$c/aarch64"; break; }
done
[ -n "$src" ] || die "no $pkgs/{systemd-edge,edge}/aarch64"

rm -rf "$out"
mkdir -p "$out/aarch64"
# Newest version of every Vera package. apk names: <name>-<ver>-r<rel>.apk
ls "$src" | grep -E '^(tessera|postmarketos-ui-tessera|sherpa-onnx)[a-z0-9._-]*-[0-9][0-9a-z._]*-r[0-9]+\.apk$' |
    sed -E 's/^(.*)-([0-9][0-9a-z._]*-r[0-9]+)\.apk$/\1 \2/' | sort -k1,1 -k2,2V |
    awk '{v[$1]=$2} END {for (n in v) print n "-" v[n] ".apk"}' |
    while read -r f; do cp "$src/$f" "$out/aarch64/$f"; done
n="$(ls "$out/aarch64" | wc -l)"
[ "$n" -gt 0 ] || die "no Vera apks in $src"
size="$(du -sm "$out" | cut -f1)"
[ "$size" -lt 900 ] || echo "publish-repo: WARNING $size MB: GitHub Pages sites are limited to 1 GB" >&2

cp "$pubkey" "$out/$keyname.rsa.pub"

# Every apk must carry a valid signature by the Vera key (the name phones look up in
# /etc/apk/keys), or phones refuse it.
python3 "$here/apk-verify-sig.py" "$out/$keyname.rsa.pub" "$out"/aarch64/*.apk ||
    die "packages not signed by $keyname.rsa (were they built with VERA_APK_KEY?)"

# index + sign, inside Alpine. $REPO is the output dir, $KEYFILE the private key.
steps='
set -eu
cd "$REPO/aarch64"
apk -q index --allow-untrusted --output APKINDEX.tar.gz_ *.apk   # signatures checked above
abuild-sign -k "$KEYFILE" APKINDEX.tar.gz_
mv APKINDEX.tar.gz_ APKINDEX.tar.gz
tar -tzf APKINDEX.tar.gz | head -2
'
abs="$(cd "$out" && pwd)"
if command -v apk >/dev/null 2>&1 && command -v abuild-sign >/dev/null 2>&1; then
    REPO="$abs" KEYFILE="$key" sh -c "$steps"
else
    rt=""
    for c in docker podman; do command -v "$c" >/dev/null 2>&1 && { rt="$c"; break; }; done
    [ -n "$rt" ] || die "need apk+abuild-sign (Alpine) or docker/podman to build the index"
    "$rt" run --rm -e REPO=/repo -e KEYFILE=/key/$keyname.rsa -v "$abs:/repo" \
        -v "$key:/key/$keyname.rsa:ro" alpine:edge \
        sh -c "apk add -q --no-cache abuild apk-tools >/dev/null && $steps"
fi

cat > "$out/index.html" <<EOF
<!DOCTYPE html><meta charset="utf-8"><title>Vera apk repository</title>
<p>Signed apk repository for Vera (postmarketOS). Not for browsing: phones running Vera
use it through <code>/etc/apk/repositories.d/vera.list</code>; install updates with
<code>apk upgrade</code>. Public key: <a href="$keyname.rsa.pub">$keyname.rsa.pub</a>.</p>
EOF
echo "published $n packages to $out ($size MB)"
