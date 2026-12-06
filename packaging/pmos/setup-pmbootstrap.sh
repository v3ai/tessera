#!/bin/sh
# Non-interactive pmbootstrap setup for CI (and fresh machines): the pmbootstrap release
# tarball, a pmaports checkout and a config for Vera. `pmbootstrap init` is interactive; this
# does what it needs without prompts.
#
#   packaging/pmos/setup-pmbootstrap.sh
#
# pmbootstrap is not on PyPI; postmarketOS documents installing it from git or the release
# tarball on gitlab.postmarketos.org and running pmbootstrap.py in place, which is what this
# does. Environment: PMBOOTSTRAP_VERSION (default 3.11.0), PMAPORTS_BRANCH (default main, the
# systemd-edge channel), PMB_WORK (default ~/.local/var/pmbootstrap), PMB_DEVICE (default
# fairphone-fp4; only the default config's device, images name theirs). Prints nothing needed.
# Needs git, curl, python3, sudo (pmbootstrap uses it for chroots).
set -eu

ver="${PMBOOTSTRAP_VERSION:-3.11.0}"
branch="${PMAPORTS_BRANCH:-main}"
work="${PMB_WORK:-$HOME/.local/var/pmbootstrap}"
src="$HOME/.local/src/pmbootstrap-$ver"

if [ ! -x "$src/pmbootstrap.py" ]; then
    mkdir -p "$HOME/.local/src"
    curl -fsSL "https://gitlab.postmarketos.org/postmarketOS/pmbootstrap/-/archive/$ver/pmbootstrap-$ver.tar.gz" |
        tar -xz -C "$HOME/.local/src"
fi
# pmbootstrap 3.11.0 bug: DeviceinfoSchema.get is wrapped in @Cache, whose wrapper does not
# bind `self`, so every call raises "Invalid cache key argument variable_name". install calls it
# for any device whose deviceinfo has no boot_filesystem (sony-pioneer, oneplus-billie2,
# jolla-c2, pine64-pinephone, ...) and dies while partitioning, leaving an all-zero image.
# The lookup is cheap: drop the cache decorator. Idempotent; a no-op once upstream fixes it.
schema="$src/pmb/parse/deviceinfo.py"
if grep -q '^    @Cache("category_name", "variable_name")$' "$schema"; then
    sed -i '/^    @Cache("category_name", "variable_name")$/d' "$schema"
    echo "setup-pmbootstrap: patched DeviceinfoSchema.get (pmbootstrap $ver cache bug)"
fi
mkdir -p "$HOME/.local/bin"
ln -sf "$src/pmbootstrap.py" "$HOME/.local/bin/pmbootstrap"

aports="$work/cache_git/pmaports"
if [ ! -d "$aports/.git" ]; then
    mkdir -p "$work/cache_git"
    git clone --depth=1 --branch "$branch" https://gitlab.postmarketos.org/postmarketOS/pmaports.git "$aports"
fi

# A work folder without a `version` file is taken for one from an old pmbootstrap that needs
# migrating, which pmbootstrap refuses ("Your work folder version needs to be migrated (from
# version  to 8)"). `pmbootstrap init` writes it; this script replaces init and has just created
# the folder (cache_git above; CI also adds config_abuild and caches), so write it here, with the
# layout version of the pmbootstrap that was installed.
if [ ! -e "$work/version" ]; then
    wv=$(sed -n 's/^work_version = \([0-9][0-9]*\).*/\1/p' "$src/pmb/config/__init__.py")
    [ -n "$wv" ] || { echo "setup-pmbootstrap: cannot read work_version from $src/pmb/config/__init__.py" >&2; exit 1; }
    echo "$wv" > "$work/version"
fi

mkdir -p "$HOME/.config"
cat > "$HOME/.config/pmbootstrap_v3.cfg" <<EOF
[pmbootstrap]
aports = $aports
work = $work
device = ${PMB_DEVICE:-fairphone-fp4}
ui = tessera
is_default_channel = False
jobs = $(nproc)
timezone = Etc/UTC

[providers]

[mirrors]
EOF
"$HOME/.local/bin/pmbootstrap" --version
