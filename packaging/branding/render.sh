#!/bin/sh
# Render the Vera logo SVGs to PNG.
#
#   packaging/branding/render.sh [PREVIEW_DIR]
#
# - The boot splash wordmark for the Plymouth theme ->
#   packaging/pmos/postmarketos-ui-tessera/splash-wordmark.png (committed: the pmOS
#   build does not need Inkscape).
# - Previews on black -> PREVIEW_DIR (default /tmp/logo-preview), not committed.
#
# Needs Inkscape 1.x (layers are cut out by object id on the full page area,
# which rsvg-convert cannot do). Run it again after editing the SVGs, then
# commit the regenerated splash-wordmark.png and refresh the checksums
# (packaging/pmos/build-local.sh does that).
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
pkg="$here/../pmos/postmarketos-ui-tessera"
preview="${1:-/tmp/logo-preview}"
logo="$here/vera-logo.svg"
lockup="$here/vera-logo-text.svg"

command -v inkscape >/dev/null || { echo "render.sh: inkscape not found" >&2; exit 1; }
mkdir -p "$preview"

ink() { inkscape "$@" 2>/dev/null; }

# Plymouth layer: the boot splash shows only the "Vera" wordmark, centred.
ink "$lockup" --export-id=wordmark --export-id-only -h 112 \
	-o "$pkg/splash-wordmark.png"

# Previews.
bg="--export-background=#000000 --export-background-opacity=1"
for s in 64 128 512; do
	# shellcheck disable=SC2086
	ink "$logo" $bg -w "$s" -h "$s" -o "$preview/vera-logo-$s.png"
done
# shellcheck disable=SC2086
ink "$lockup" $bg -h 256 -o "$preview/vera-logo-text.png"
ink "$logo" -w 512 -h 512 -o "$preview/vera-logo-transparent.png"

echo "splash:        $pkg/splash-wordmark.png"
echo "previews:      $preview/"
