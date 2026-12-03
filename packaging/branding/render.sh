#!/bin/sh
# Render the Vera logo SVGs to PNG.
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
logo="$here/vera-logo.svg"
lockup="$here/vera-logo-text.svg"

command -v inkscape >/dev/null || { echo "render.sh: inkscape not found" >&2; exit 1; }
mkdir -p "$preview"

ink() { inkscape "$@" 2>/dev/null; }

# Plymouth layers: one 512 x 512 PNG per segment of the V (same canvas, so the
# theme can stack them at one position and fade them individually), the faint
# base copy of the V, the full coloured V, the travelling glow, and the wordmark alone.
# Hidden in the SVG (so previews show one seamless stroke); un-hide for export.
segsvg="$(mktemp --suffix=.svg)"
trap 'rm -f "$segsvg"' EXIT
sed 's/ display="none"//' "$logo" >"$segsvg"
for n in 0 1 2 3; do
	ink "$segsvg" --export-id="seg-$n" --export-id-only --export-area-page \
		-w 512 -h 512 -o "$pkg/splash-seg-$n.png"
done
ink "$logo" --export-id=base --export-id-only --export-area-page \
	-w 512 -h 512 -o "$pkg/splash-base.png"
ink "$logo" --export-id=full --export-id-only --export-area-page \
	-w 512 -h 512 -o "$pkg/splash-full.png"
ink "$here/vera-glow.svg" -w 256 -h 256 -o "$pkg/splash-glow.png"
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

echo "splash layers: $pkg/splash-*.png"
echo "previews:      $preview/"
