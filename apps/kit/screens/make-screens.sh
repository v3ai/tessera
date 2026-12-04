#!/usr/bin/env bash
# Regenerates the Kit screenshots next to this script (needs a build).
#   apps/kit/screens/make-screens.sh [name...] [--gl]     (no name: all of them)
# A name selects every screenshot whose name contains it ("lists" -> lists, lists-dark, ...).
#
# - Foundations (type ramp, text sizes, colour set, elevation, reduce transparency / motion),
#   controls, menus and overlays are taken in the gallery app; text size / accessibility options
#   come from TESSERA_KIT_SETTINGS (same shape as settings.json).
# - Navigation / list / tab scenes live in scenes/*.qml and are loaded into the kitgallery
#   binary's screenshot mode through TESSERA_APP_SHOT_QML (they are not part of the Kit module).
# - Components without a gallery page (pickers, menus, progress, buttons, slider ticks) are drawn
#   by shots/tst_shots.qml (tessera-qmltest, software renderer, scale 2).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SHOT="$ROOT/apps/tools/app-shot.sh"
ONLY=()
EXTRA=()
for a in "$@"; do
    if [ "$a" = "--gl" ]; then EXTRA+=(--gl); else ONLY+=("$a"); fi
done

want() {
    [ ${#ONLY[@]} -eq 0 ] && return 0
    for n in "${ONLY[@]}"; do [[ "$1" == *"$n"* ]] && return 0; done
    return 1
}

# ---------------------------------------------------------------- gallery pages
go() { printf '{"call":{"objectName":"gallery","method":"go","args":["%s"]}},{"wait":900}' "$1"; }
gshot() { # name settings-json script [options...]
    local name="$1" settings="$2" script="$3"; shift 3
    want "$name" || return 0
    TESSERA_KIT_SETTINGS="$settings" "$SHOT" kitgallery "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 \
        | grep -v propagateSizeHints || true
}
LARGE='{"display":{"textSize":6},"accessibility":{"boldText":true}}'
AX='{"display":{"textSize":9},"accessibility":{"largerText":true}}'
IC='{"accessibility":{"increaseContrast":true}}'
RT='{"accessibility":{"reduceTransparency":true}}'
LONG='[{"text":"Delete Every Photo Forever","destructive":true},{"text":"Keep Them All","bold":true}]'
MANY='['
for i in $(seq 1 13); do MANY="$MANY{\"text\":\"Choice $i\"}"; [ "$i" -lt 13 ] && MANY="$MANY,"; done
MANY="$MANY]"

gshot lists '{}' "$(go lists)"
gshot lists-dark '{}' "$(go lists)" --dark
gshot lists-ic-dark "$IC" "$(go lists)" --dark
gshot lists-ax "$AX" "$(go lists)"
gshot controls '{}' "$(go controls)"
gshot controls-dark '{}' "$(go controls)" --dark
# Knob held mid-drag: the lens.
gshot toggle-pressed '{}' "$(go controls),{\"drag\":{\"from\":[345,162],\"to\":[336,162],\"ms\":200,\"release\":false}},{\"wait\":300}"
gshot slider-pressed '{}' "$(go controls),{\"drag\":{\"from\":[148,250],\"to\":[200,250],\"ms\":300,\"release\":false}},{\"wait\":300}"
gshot alert '{}' "$(go presentation),{\"tap\":[200,250]},{\"wait\":1000}"
gshot alert-dark '{}' "$(go presentation),{\"tap\":[200,250]},{\"wait\":1000}" --dark
gshot alert-largetext "$LARGE" "$(go presentation),{\"call\":{\"objectName\":\"alert\",\"method\":\"present\"}},{\"wait\":1000}"
gshot alert-stacked '{}' "$(go presentation),{\"set\":{\"objectName\":\"alert\",\"property\":\"actions\",\"value\":$LONG}},{\"tap\":[200,250]},{\"wait\":1000},{\"expect\":{\"objectName\":\"alertAction1\",\"property\":\"width\",\"min\":200}}"
gshot action-sheet '{}' "$(go presentation),{\"tap\":[200,206]},{\"wait\":1000}"
gshot action-sheet-dark '{}' "$(go presentation),{\"call\":{\"objectName\":\"actionSheet\",\"method\":\"present\"}},{\"wait\":1000}" --dark
gshot action-sheet-many '{}' "$(go presentation),{\"set\":{\"objectName\":\"actionSheet\",\"property\":\"actions\",\"value\":$MANY}},{\"tap\":[200,206]},{\"wait\":1000}"
gshot sheet '{}' "$(go presentation),{\"tap\":[200,162]},{\"wait\":1000}"
gshot sheet-dark '{}' "$(go presentation),{\"call\":{\"objectName\":\"sheet\",\"method\":\"present\",\"args\":[\"large\"]}},{\"wait\":1000}" --dark
gshot sheet-large '{}' "$(go presentation),{\"tap\":[200,162]},{\"wait\":1000},{\"call\":{\"objectName\":\"sheet\",\"method\":\"setDetent\",\"args\":[\"large\"]}},{\"wait\":1000}"
gshot context-menu-soft '{}' "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}"
gshot context-menu '{}' "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}" --gl
gshot context-menu-rt "$RT" "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}"
# Reduce motion: a push cross-fades (100 ms in: both pages in place, the new one half visible).
gshot kit-rm-push-mid '{"reduceMotion":true}' "{\"call\":{\"objectName\":\"gallery\",\"method\":\"go\",\"args\":[\"lists\"]}},{\"wait\":120}"

# ---------------------------------------------------------------- navigation, lists, tabs (scenes)
shot() { # name scene script [options...]
    local name="$1" scene="$2" script="$3"; shift 3
    want "$name" || return 0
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

# Blur quality: the same scene (backdrop + material panel over moving stripes) at both qualities (GL).
for q in full efficient; do
    want "blur-$q-scene" || continue
    TESSERA_KIT_SETTINGS="{\"display\":{\"blurQuality\":\"$q\"}}" TESSERA_APP_SHOT_QML="$HERE/scenes/Blur.qml" \
        "$SHOT" kitgallery "$HERE/blur-$q-scene.png" --gl --script '[{"wait":1200}]' 2>&1 | grep -v propagateSizeHints || true
done
# ... and a context menu / alert over text in the gallery (text behind must be as unreadable in efficient as in full).
for q in full efficient; do
    for what in menu alert; do
        want "blur-$q-$what" || continue
        if [ "$what" = menu ]; then act='{"longpress":[120,300],"ms":700}'; else act='{"tap":[200,250]}'; fi
        TESSERA_KIT_SETTINGS="{\"display\":{\"blurQuality\":\"$q\"}}" "$SHOT" kitgallery "$HERE/blur-$q-$what.png" --gl \
            --script "[$(go presentation),$act,{\"wait\":1200}]" 2>&1 | grep -v propagateSizeHints || true
    done
done

# ---------------------------------------------------------------- components without a gallery page
SHOTS='pickers|context-menu-preview|menu|slider-ticks|progress|buttons'
funcs=()
run_shots=0
if [ ${#ONLY[@]} -eq 0 ]; then
    run_shots=1
else
    for n in "${ONLY[@]}"; do
        if printf '%s\n' "$n" | grep -qE "^($SHOTS)"; then
            run_shots=1
            funcs+=("KitShots::test_${n//-/_}")
        fi
    done
fi
if [ "$run_shots" = 1 ]; then
    QT_QPA_PLATFORM=offscreen TESSERA_MOCK=1 QT_QUICK_CONTROLS_STYLE=Basic \
        XDG_CONFIG_HOME="${BUILD:-$ROOT/build}/test-config" \
        "${BUILD:-$ROOT/build}/bin/tessera-qmltest" -input "$HERE/shots/tst_shots.qml" \
        -import "${BUILD:-$ROOT/build}/qml" "${funcs[@]}" 2>&1 | grep -E "saved|FAIL" || true
fi
echo "screens written to $HERE"
