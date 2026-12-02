#!/bin/sh
# ctest app.bash.launcher: tessera-app-bash with a fake foot.
#
#   launcher_test.sh <tessera-app-bash> <foot.ini> [shell, default /bin/sh]
#
# Checks: foot gets --app-id=org.tessera.Bash, --title=Bash, the foot.ini
# installed next to the launcher (<prefix>/share/tessera/bash) and "bash -l"
# (bash on PATH) or "sh -l" (no bash); the user's
# ~/.config/tessera/bash/foot.ini wins; foot < 1.26 gets a copy whose colour
# section is [colors]; no foot -> exit 127. With a real foot installed, foot.ini
# passes `foot --check-config`.
set -u
launcher="$1"
SH="${3:-/bin/sh}" # shell that runs the launcher, e.g. "busybox sh" (the device shell)
ini="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT
fail=0
ok() { echo "ok $1"; }
no() { echo "FAIL $1"; fail=1; }
check() { # name command...
    name="$1"; shift
    if "$@"; then ok "$name"; else no "$name"; fi
}
has() { grep -qxF -- "$2" "$1" 2>/dev/null; }

# Full path of a program on PATH (`command -v` prints bare applet names in a
# standalone BusyBox shell).
path_of() {
    old_ifs="$IFS"; IFS=:
    for d in $PATH; do
        if [ -n "$d" ] && [ -f "$d/$1" ] && [ -x "$d/$1" ]; then
            IFS="$old_ifs"; echo "$d/$1"; return 0
        fi
    done
    IFS="$old_ifs"; return 1
}
real_foot="$(path_of foot || true)"
# The launcher's shell by full path: the runs below have a PATH of fakes only.
sh_cmd="${SH%% *}"
case "$SH" in *" "*) sh_args="${SH#* }" ;; *) sh_args= ;; esac
case "$sh_cmd" in
/*) ;;
*) sh_cmd="$(path_of "$sh_cmd")" || { echo "SKIP: $SH not found"; exit 0; } ;;
esac

# The launcher and foot.ini as installed: <prefix>/bin, <prefix>/share/tessera/bash.
mkdir -p "$tmp/prefix/bin" "$tmp/prefix/share/tessera/bash"
cp "$launcher" "$tmp/prefix/bin/tessera-app-bash"
chmod +x "$tmp/prefix/bin/tessera-app-bash"
cp "$ini" "$tmp/prefix/share/tessera/bash/foot.ini"
installed="$tmp/prefix/share/tessera/bash/foot.ini"

# PATH dirs: tools the launcher needs (no bash in "nobash"), plus a fake foot.
mkdir -p "$tmp/nobash" "$tmp/withbash" "$tmp/nofoot" "$tmp/home" "$tmp/run"
chmod 700 "$tmp/run"
for t in sh sed mv mktemp cat cp; do
    p="$(path_of "$t")" || { echo "SKIP: $t missing"; exit 0; }
    ln -s "$p" "$tmp/nobash/$t"
    ln -s "$p" "$tmp/withbash/$t"
    ln -s "$p" "$tmp/nofoot/$t"
done
ln -s "$(path_of sh)" "$tmp/withbash/bash" # any shell will do: only its name is checked
cat > "$tmp/foot" <<'EOF'
#!/bin/sh
if [ "${1:-}" = --version ]; then
    echo "foot version: ${FAKE_FOOT_VERSION:-1.26.1} (+pgo +ime +graphemes -assertions)"
    exit 0
fi
printf '%s\n' "$@" > "$FAKE_LOG/foot.args"
pwd > "$FAKE_LOG/foot.cwd"
for a in "$@"; do
    case "$a" in --config=*) cp "${a#--config=}" "$FAKE_LOG/foot.ini" ;; esac
done
exit 0
EOF
chmod +x "$tmp/foot"
ln -s "$tmp/foot" "$tmp/nobash/foot"
ln -s "$tmp/foot" "$tmp/withbash/foot"

run() { # PATH-dir extra-env...
    dir="$1"; shift
    rm -f "$tmp"/foot.*
    env -i PATH="$tmp/$dir" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" FAKE_LOG="$tmp" "$@" \
        "$sh_cmd" $sh_args "$tmp/prefix/bin/tessera-app-bash" > "$tmp/out" 2>&1
}

# 1. bash installed, current foot.
run withbash
check "exit 0" [ $? -eq 0 ]
check "app id" has "$tmp/foot.args" "--app-id=org.tessera.Bash"
check "title" has "$tmp/foot.args" "--title=Bash"
check "config" has "$tmp/foot.args" "--config=$installed"
check "bash login shell" sh -c "tail -n 3 '$tmp/foot.args' | tr '\n' ' ' | grep -qx -- '-- bash -l '"
check "starts in HOME" has "$tmp/foot.cwd" "$tmp/home"
check "quiet" [ ! -s "$tmp/out" ]

# 2. No bash: sh.
run nobash
check "sh login shell without bash" sh -c "tail -n 2 '$tmp/foot.args' | tr '\n' ' ' | grep -qx -- 'sh -l '"

# 3. The user's copy wins.
mkdir -p "$tmp/home/.config/tessera/bash"
printf '[main]\nfont=monospace:size=12\n' > "$tmp/home/.config/tessera/bash/foot.ini"
run withbash
check "user config wins" has "$tmp/foot.args" "--config=$tmp/home/.config/tessera/bash/foot.ini"
rm -rf "$tmp/home/.config"

# 4. foot 1.25: [colors-dark] becomes [colors] in a copy under XDG_RUNTIME_DIR.
run withbash FAKE_FOOT_VERSION=1.25.0
check "old foot gets a copy" has "$tmp/foot.args" "--config=$tmp/run/tessera-bash-foot.ini"
check "copy uses [colors]" has "$tmp/foot.ini" "[colors]"
check "copy has no [colors-dark]" sh -c "! grep -q '^\[colors-dark\]' '$tmp/foot.ini'"
check "copy keeps the palette" has "$tmp/foot.ini" "background=000000"
run withbash FAKE_FOOT_VERSION=1.9.2
check "foot 1.9 gets the copy too" has "$tmp/foot.args" "--config=$tmp/run/tessera-bash-foot.ini"
run withbash FAKE_FOOT_VERSION=2.0.0
check "foot 2.0 reads foot.ini" has "$tmp/foot.args" "--config=$installed"

# 5. No foot.
run nofoot
check "no foot: 127" [ $? -eq 127 ]
check "no foot: says so" grep -q "foot is not installed" "$tmp/out"

# foot.ini itself: the shipped colour section and no blinking cursor (idle redraws).
check "foot.ini uses [colors-dark]" has "$ini" "[colors-dark]"
check "foot.ini: cursor does not blink" has "$ini" "blink=no"
if [ -n "$real_foot" ]; then
    # Older foot reads the [colors] copy the launcher makes for it.
    v="$("$real_foot" --version | sed -n 's/^foot version: \([0-9]*\)\.\([0-9]*\).*/\1 \2/p')"
    cfg="$ini"
    if [ "${v% *}" -eq 1 ] && [ "${v#* }" -lt 26 ]; then
        sed 's/^\[colors-dark\]/[colors]/' "$ini" > "$tmp/check.ini"
        cfg="$tmp/check.ini"
    fi
    check "foot --check-config" "$real_foot" --check-config --config="$cfg"
else
    echo "skip foot --check-config (foot not installed)"
fi

exit $fail
