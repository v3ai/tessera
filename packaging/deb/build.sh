#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds source directories (packaging/deb/<name>, packaging/kernel/<soc>,
# packaging/devices/<device>) into .deb files. Run as root on Ubuntu 26.04 arm64; CI uses a
# bare ubuntu:26.04 container on an arm64 runner. See docs/OS-BASE.md.
#
#   packaging/deb/build.sh [--out DIR] [--work DIR] [--version-suffix S] SOURCE_DIR...
#
# A source directory holds debian/, version, and optionally sources and prepare.sh:
#   version      "0.8.0-1vera1"; "@PROJECT@" stands for the version in CMakeLists.txt
#                ("@PROJECT@-1vera1"; without a revision "-1vera1" is added)
#   sources      one download per line: "<sha512> <file name> <url>"; the file is checked and
#                left in the work directory as it is (an archive is unpacked by prepare.sh)
#   prepare.sh   run in the work directory with VERA_ROOT set to the repository root
# For each source, in the order given: copy, download, prepare, write debian/changelog, install
# the build dependencies, dpkg-buildpackage -b, move the .debs to --out. --out is an apt source
# (pinned above Ubuntu) during the run, so later packages build against earlier ones.
#
# --version-suffix (a build that is not a release tag, "~git<date>.<commit>") is put before the
# revision of the packages whose version is @PROJECT@, so they sort before the release.
# Pinned third-party versions stay as they are, or ">= upstream" dependencies would break.
#
# DEB_BUILD_OPTIONS is passed on (nocheck also skips the test-only build dependencies);
# without parallel= every core is used.
set -eu

root=$(cd "$(dirname "$0")/../.." && pwd)
out=$root/out/deb
work=$root/out/deb-work
suffix=

while [ $# -gt 0 ]; do
	case "$1" in
	--out) out=$2; shift 2 ;;
	--work) work=$2; shift 2 ;;
	--version-suffix) suffix=$2; shift 2 ;;
	--) shift; break ;;
	-*) echo "unknown option: $1" >&2; exit 2 ;;
	*) break ;;
	esac
done
if [ $# -eq 0 ]; then
	echo "usage: $0 [--out DIR] [--work DIR] [--version-suffix S] SOURCE_DIR..." >&2
	exit 2
fi
[ "$(id -u)" = 0 ] || { echo "build.sh needs root (it installs packages)" >&2; exit 1; }

# Source directories are relative to where the script was started.
sources=
for d in "$@"; do
	# debian/ may come from a pinned download (prepare.sh)
	[ -f "$d/version" ] || { echo "not a source directory: $d" >&2; exit 2; }
	sources="$sources $(cd "$d" && pwd)"
done
mkdir -p "$out" "$work"
out=$(cd "$out" && pwd)
work=$(cd "$work" && pwd)

export DEBIAN_FRONTEND=noninteractive
export VERA_ROOT=$root
# The work directory may be below our own git checkout: a source that derives its version from git
# (libcamera, lpac) must not find that one.
export GIT_CEILING_DIRECTORIES=$work
case " ${DEB_BUILD_OPTIONS:-} " in
*" parallel="*) ;;
*) DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:+$DEB_BUILD_OPTIONS }parallel=$(nproc)" ;;
esac
export DEB_BUILD_OPTIONS
profile=
case " $DEB_BUILD_OPTIONS " in
*" nocheck "*) profile=nocheck ;;
esac

# What building needs besides each package's own build dependencies. xz-utils and bzip2 unpack
# the archives prepare.sh scripts get; apt-utils has apt-ftparchive. Ubuntu's deb-src lines stay
# off: a source package is downloaded through "sources" when one is needed.
apt-get update
apt-get install -y --no-install-recommends \
	apt-utils build-essential bzip2 ca-certificates curl debhelper dpkg-dev xz-utils

# The output directory as a flat apt repository. The pin puts it above Ubuntu: our rebuilds of
# Ubuntu packages win even when Ubuntu has a newer revision.
list=/etc/apt/sources.list.d/vera-local.list
echo "deb [trusted=yes] file:$out ./" > "$list"
cat > /etc/apt/preferences.d/vera-local <<'PIN'
Package: *
Pin: release o=vera-local
Pin-Priority: 1001
PIN
refresh_repo() {
	(
		cd "$out"
		apt-ftparchive packages . > Packages
		apt-ftparchive -o APT::FTPArchive::Release::Origin=vera-local release . > Release.new
		mv Release.new Release
	)
	apt-get update -o Dir::Etc::sourcelist="$list" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0
}
refresh_repo
apt-get update

project_version=$(sed -n 's/^project([A-Za-z0-9_]* VERSION \([0-9][0-9.]*\).*/\1/p' "$root/CMakeLists.txt" | head -n 1)

for src in $sources; do
	name=$(basename "$src")
	echo "=== $name"
	pkgwork=$work/$name
	dir=$pkgwork/src
	rm -rf "$pkgwork"
	mkdir -p "$dir"
	cp -a "$src/." "$dir/"
	cd "$dir"

	# Pinned downloads.
	if [ -f sources ]; then
		while read -r sum file url; do
			case "$sum" in ''|'#'*) continue ;; esac
			[ -n "$file" ] && [ -n "$url" ] || { echo "$name: bad line in sources: $sum" >&2; exit 1; }
			curl -fsSL --retry 8 --retry-all-errors --connect-timeout 30 -o "$file" "$url"
			echo "$sum  $file" | sha512sum -c -
		done < sources
	fi

	if [ -x prepare.sh ]; then
		./prepare.sh
	elif [ -f prepare.sh ]; then
		sh prepare.sh
	fi

	[ -f debian/control ] || { echo "$name: no debian/control" >&2; exit 1; }
	version=$(sed -n '1p' "$src/version")
	# Our own files must not be in the source tree during the build: with it in the include
	# path, "version" is what C++ gets for <version>.
	for file in version sources prepare.sh; do
		if [ -f "$file" ] && cmp -s "$file" "$src/$file"; then rm "$file"; fi
	done

	# debian/changelog
	case "$version" in
	*@PROJECT@*)
		[ -n "$project_version" ] || { echo "no project version in CMakeLists.txt" >&2; exit 1; }
		version=$(echo "$version" | sed "s/@PROJECT@/$project_version/")
		case "$version" in *-*) ;; *) version="$version-1vera1" ;; esac
		if [ -n "$suffix" ]; then
			version="${version%-*}$suffix-${version##*-}"
		fi
		;;
	esac
	source=$(sed -n 's/^Source: *//p' debian/control | head -n 1)
	{
		echo "$source ($version) resolute; urgency=medium"
		echo
		echo "  * Build from the repository."
		echo
		echo " -- Tessera developers <tessera@example.invalid>  $(date -R -u)"
	} > debian/changelog

	# Build dependencies, then the package.
	apt-get build-dep -y --no-install-recommends ${profile:+-o APT::Build-Profiles=$profile} ./
	dpkg-buildpackage -b -us -uc ${profile:+-P$profile}

	# The .debs are next to the source directory. Debug symbol packages (.ddeb), .buildinfo
	# and .changes stay behind.
	cd "$root"
	mv "$pkgwork"/*.deb "$out/"
	refresh_repo
	rm -rf "$dir"
done

echo "packages in $out"
