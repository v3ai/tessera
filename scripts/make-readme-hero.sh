#!/bin/bash
# Builds the README hero: five screens in rounded phone bezels, side by side,
# on a transparent background (reads on light and dark GitHub themes).
#
# Regenerate docs/screens/hero.png (needs ImageMagick 7 and Xvfb):
#   W=$(mktemp -d); S=build/bin/tessera-shot
#   $S --backend xvfb --state '{"locked":true}' --out $W/lock.png
#   $S --backend xvfb --state '{"locked":false}' --out $W/home.png
#   $S --backend xvfb --state '{"locked":false,"ccOpen":true}' --out $W/cc.png
#   cp apps/settings/screens/phone-light.png $W/settings.png
#   cp apps/weather/screens/phone-light.png $W/weather.png
#   scripts/make-readme-hero.sh $W "$PWD/docs/screens/hero.png" \
#       lock.png home.png cc.png settings.png weather.png
set -euo pipefail
D="${1:?work dir}"; OUT="${2:?output png}"
W=472; H=1022          # 60 % of the 786x1702 (scale 2) captures
R=58                   # screen corner radius
B=12                   # bezel
GAP=44
cd "$D"
i=0
for f in "${@:3}"; do
  # screen with rounded corners
  magick "$f" -resize ${W}x${H}! \
    \( -size ${W}x${H} xc:none -fill white -draw "roundrectangle 0,0,$((W-1)),$((H-1)),$R,$R" \) \
    -alpha set -compose DstIn -composite s$i.png
  # bezel behind it, then a soft shadow
  BW=$((W+2*B)); BH=$((H+2*B))
  magick -size ${BW}x${BH} xc:none -fill '#0d0d0f' \
    -draw "roundrectangle 0,0,$((BW-1)),$((BH-1)),$((R+B)),$((R+B))" \
    s$i.png -geometry +$B+$B -compose over -composite p$i.png
  magick p$i.png \( +clone -background '#000' -shadow 35x14+0+10 \) +swap \
    -background none -layers merge +repage q$i.png
  i=$((i+1))
done
files=(); for ((k=0;k<i;k++)); do files+=(q$k.png); done
magick -background none "${files[@]}" +repage -splice ${GAP}x0 +append -chop ${GAP}x0 \
  +repage -bordercolor none -border 24 +repage -depth 8 -define png:compression-level=9 "$OUT"
magick identify "$OUT"
