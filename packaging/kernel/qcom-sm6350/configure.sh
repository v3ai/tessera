#!/bin/sh
# Makes linux/.config: "config" (the SoC family's configuration) with vera.config on top, then
# checks that every line of vera.config is in the result. An option whose dependencies are not
# met disappears without an error in kconfig; better a failed build than a phone that does not
# boot.
#
#   configure.sh <kernel source> <make arguments...>
set -eu
here=$(cd "$(dirname "$0")" && pwd)
linux=$1
shift

cd "$linux"
scripts/kconfig/merge_config.sh -m -O . "$here/config" "$here/vera.config" > /dev/null
make "$@" olddefconfig

missing=0
while read -r line; do
	case "$line" in
	"# CONFIG_"*" is not set")
		option=${line#\# }
		option=${option%% *}
		# Off, or gone because something it depends on is off.
		! grep -q "^$option=" .config && continue ;;
	CONFIG_*)
		grep -qxF "$line" .config && continue
		option=${line%%=*} ;;
	*) continue ;;
	esac
	echo "vera.config wants: $line; the kernel has: $(grep -E "^(# )?$option[= ]" .config || echo nothing)" >&2
	missing=1
done < "$here/vera.config"
exit "$missing"
