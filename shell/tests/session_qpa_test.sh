#!/bin/sh
# tessera-session must start the compositor on eglfs even when the login profile
# (postmarketos-base-ui-qt-wayland: /etc/profile.d/qt-wayland.sh) exports the
# client-side QT_QPA_PLATFORM=wayland. Usage: session_qpa_test.sh <tessera-session>
set -u
session="$1"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT
printf '#!/bin/sh\necho "QPA=$QT_QPA_PLATFORM"\n' > "$tmp/tessera"
chmod +x "$tmp/tessera"
fail=0
run() { # name expected [env assignments...]
    name="$1"; want="$2"; shift 2
    got="$(env -i PATH="$tmp:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$tmp" DBUS_SESSION_BUS_ADDRESS=x TESSERA_SESSION_JOURNAL=0 "$@" sh "$session" 2>&1)"
    if [ "$got" != "QPA=$want" ]; then
        echo "FAIL $name: got '$got', want 'QPA=$want'"
        fail=1
    else
        echo "ok $name"
    fi
}
run default eglfs
run profile_wayland eglfs QT_QPA_PLATFORM=wayland
run profile_wayland_egl eglfs QT_QPA_PLATFORM=wayland-egl
run explicit_override linuxfb TESSERA_QPA=linuxfb
run explicit_beats_profile linuxfb TESSERA_QPA=linuxfb QT_QPA_PLATFORM=wayland
run legacy_override linuxfb QT_QPA_PLATFORM=linuxfb
exit $fail
