#!/usr/bin/env bash
# Regenerates the Kit screenshots next to this script (needs a build).
#   apps/kit/screens/make-screens.sh [name-filter] [--gl]
#
# Foundations (type ramp, text sizes, colour set, elevation, shapes, reduce motion) are taken in
# the gallery app; text size / accessibility options come from TESSERA_KIT_SETTINGS (same shape
# as settings.json).
# Navigation / list / tab scenes live in scenes/*.qml and are loaded into the kitgallery binary's
# screenshot mode through TESSERA_APP_SHOT_QML (they are not part of the Kit module).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
FILTER="${1:-}"
[ "$FILTER" = "--gl" ] && FILTER=""
EXTRA=()
for a in "$@"; do [ "$a" = "--gl" ] && EXTRA+=(--gl); done

# ---------------------------------------------------------------- foundations (gallery pages)
go() { printf '{"call":{"objectName":"gallery","method":"go","args":["%s"]}},{"wait":900}' "$1"; }
gshot() { # name settings-json script [options...]
    local name="$1" settings="$2" script="$3"; shift 3
    if [ -n "$FILTER" ] && [[ "$name" != *"$FILTER"* ]]; then return; fi
    TESSERA_KIT_SETTINGS="$settings" "$SHOT" kitgallery "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 \
        | grep -v propagateSizeHints || true
}
LARGE='{"display":{"textSize":6},"accessibility":{"boldText":true}}'
AX='{"display":{"textSize":9},"accessibility":{"largerText":true}}'
IC='{"accessibility":{"increaseContrast":true}}'
RT='{"accessibility":{"reduceTransparency":true}}'

gshot lists '{}' "$(go lists)"
gshot lists-dark '{}' "$(go lists)" --dark
gshot lists-ic-dark "$IC" "$(go lists)" --dark
gshot lists-ax "$AX" "$(go lists)"
gshot controls '{}' "$(go controls)"
gshot controls-dark '{}' "$(go controls)" --dark
gshot alert '{}' "$(go presentation),{\"call\":{\"objectName\":\"alert\",\"method\":\"present\"}},{\"wait\":1000}"
gshot alert-largetext "$LARGE" "$(go presentation),{\"call\":{\"objectName\":\"alert\",\"method\":\"present\"}},{\"wait\":1000}"
gshot action-sheet-dark '{}' "$(go presentation),{\"call\":{\"objectName\":\"actionSheet\",\"method\":\"present\"}},{\"wait\":1000}" --dark
gshot sheet-dark '{}' "$(go presentation),{\"call\":{\"objectName\":\"sheet\",\"method\":\"present\",\"args\":[\"large\"]}},{\"wait\":1000}" --dark
gshot context-menu-rt "$RT" "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}"
# Reduce motion: a push cross-fades (100 ms in: both pages in place, the new one half visible).
gshot kit-rm-push-mid '{"reduceMotion":true}' "{\"call\":{\"objectName\":\"gallery\",\"method\":\"go\",\"args\":[\"lists\"]}},{\"wait\":120}"

# ---------------------------------------------------------------- navigation, lists, tabs (scenes)
shot() { # name scene script [options...]
    local name="$1" scene="$2" script="$3"; shift 3
    if [ -n "$FILTER" ] && [[ "$name" != *"$FILTER"* ]]; then return; fi
    TESSERA_APP_SHOT_QML="$HERE/scenes/$scene.qml" \
        "$SHOT" kitgallery "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 \
        | grep -v propagateSizeHints || true
}
drag() { # x0 y0 x1 y1 ms release
    printf '{"drag":{"from":[%s,%s],"to":[%s,%s],"ms":%s,"release":%s}}' "$@"
}

N=Navigation
shot navigation $N '{"wait":100}'
shot navigation-dark $N '{"wait":100}' --dark
# Drag up 30 pt, held: the large title moves with the content at full opacity.
shot navigation-collapsing $N "$(drag 200 600 200 570 300 false),{\"wait\":200}"
# Scrolled past the threshold: inline title + soft edge effect.
shot navigation-collapsed $N '{"set":{"objectName":"list","property":"contentY","value":200}},{"wait":500},{"expect":{"objectName":"navigationPage","property":"inlineTitleShown","value":true}}'
shot navigation-collapsed-dark $N '{"set":{"objectName":"list","property":"contentY","value":200}},{"wait":500}' --dark
# Pulled down 150 pt, held: the title follows and grows a little.
shot navigation-pulled $N "$(drag 200 300 200 450 400 false),{\"wait\":100}"
# Mid push: bar items cross-fade, the inline title slides in.
shot navigation-push-mid $N '{"tap":[200,161]},{"wait":150}'
shot navigation-detail $N '{"tap":[200,161]},{"wait":900}'
shot navigation-detail-dark $N '{"tap":[200,161]},{"wait":900}' --dark
# Content back swipe from the middle of the page, held half way.
shot navigation-backswipe $N "{\"tap\":[200,161]},{\"wait\":900},$(drag 120 500 300 500 400 false),{\"wait\":100}"
# Swipe actions: open, full swipe held past the threshold, leading side.
shot lists-swipe $N "$(drag 330 375 210 375 400 true),{\"wait\":700}"
shot lists-fullswipe $N "$(drag 370 375 120 375 700 false),{\"wait\":300}"
shot lists-swipe-leading $N "$(drag 60 375 170 375 400 true),{\"wait\":700}"
shot lists-swipe-dark $N "$(drag 330 375 210 375 400 true),{\"wait\":700}" --dark
# Pull to refresh: mid pull (before the threshold) and released while refreshing (held open).
shot lists-refresh-pull $N "$(drag 200 300 200 360 400 false),{\"wait\":100}"
shot lists-refreshing $N "$(drag 200 300 200 560 600 true),{\"wait\":900}"
T=Tabs
shot tabs $T '{"wait":200}'
shot tabs-dark $T '{"wait":200}' --dark
# Finger held on the bar between the second and third item: platter follows, enlarged.
shot tabs-drag $T "$(drag 85 750 225 750 500 false),{\"wait\":250}"
shot toolbar Toolbar '{"wait":200}'
shot toolbar-dark Toolbar '{"wait":200}' --dark
echo "screens written to $HERE"
