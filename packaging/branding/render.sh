#!/bin/sh
# Render the Tessera logo SVGs to PNG.
#
#   packaging/branding/render.sh [PREVIEW_DIR]
#
# - Boot splash layers for the Plymouth theme ->
#   packaging/pmos/postmarketos-ui-tessera/splash-*.png (committed: the pmOS
#   build does not need Inkscape).
# - Previews on black -> PREVIEW_DIR (default /tmp/logo-preview), not committed.
#
# Needs Inkscape 1.x (layers are cut out by object id on the full page area,
# which rsvg-convert cannot do). Run it again after editing the SVGs, then
# commit the regenerated splash-*.png and refresh the checksums
# (packaging/pmos/build-local.sh does that).
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
pkg="$here/../pmos/postmarketos-ui-tessera"
preview="${1:-/tmp/logo-preview}"
logo="$here/tessera-logo.svg"
lockup="$here/tessera-logo-text.svg"

command -v inkscape >/dev/null || { echo "render.sh: inkscape not found" >&2; exit 1; }
mkdir -p "$preview"

ink() { inkscape "$@" 2>/dev/null; }

# Plymouth layers: one 512 x 512 PNG per tile (same canvas, so the theme can
# stack them at one position and fade them individually), the chips, and the
# wordmark alone.
for n in 0 1 2 3 4; do
	ink "$logo" --export-id="tile-$n" --export-id-only --export-area-page \
		-w 512 -h 512 -o "$pkg/splash-tile-$n.png"
done
ink "$logo" --export-id=chips --export-id-only --export-area-page \
	-w 512 -h 512 -o "$pkg/splash-chips.png"
ink "$lockup" --export-id=wordmark --export-id-only -h 112 \
	-o "$pkg/splash-wordmark.png"

# Previews.
bg="--export-background=#000000 --export-background-opacity=1"
for s in 64 128 512; do
	# shellcheck disable=SC2086
	ink "$logo" $bg -w "$s" -h "$s" -o "$preview/tessera-logo-$s.png"
done
# shellcheck disable=SC2086
ink "$lockup" $bg -h 256 -o "$preview/tessera-logo-text.png"
ink "$logo" -w 512 -h 512 -o "$preview/tessera-logo-transparent.png"

echo "splash layers: $pkg/splash-*.png"
echo "previews:      $preview/"
