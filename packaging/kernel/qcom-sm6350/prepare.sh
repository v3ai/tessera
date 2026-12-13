#!/bin/sh
# Unpacks the kernel into linux/ and fills in the kernel release.
#
# The release is "<version>-qcom-sm6350" (version 7.3.0-1 gives 7.3.0-1-qcom-sm6350) and part of
# the package name: raise the revision in "version" for every change to the kernel or its
# configuration. The new kernel is then installed next to the running one, whose modules stay.
set -eu

version=$(sed -n 1p version)
release=$version-qcom-sm6350
echo "$release" > debian/release
sed -i "s/@RELEASE@/$release/g" debian/control
for script in preinst postinst prerm postrm; do
	sed -e "s/@RELEASE@/$release/g" -e "s/@SCRIPT@/$script/g" debian/maintscript.in \
		> "debian/linux-image-$release.$script"
done

mkdir linux
tar -xzf linux-v*.tar.gz -C linux --strip-components=1

# The version of the source must be the one the packages are named after.
source=$(sed -n 's/^\(VERSION\|PATCHLEVEL\|SUBLEVEL\) = //p' linux/Makefile | paste -sd.)
if [ "$source" != "${version%-*}" ]; then
	echo "\"version\" says ${version%-*}, the kernel source is $source" >&2
	exit 1
fi
