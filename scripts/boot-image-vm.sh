#!/bin/bash
# Boot a phone image in a virtual machine, with Ubuntu's kernel in place of the phone's.
#
#   sudo scripts/boot-image-vm.sh IMAGE_DIR OUT_DIR
#
# IMAGE_DIR holds vera-*.img.zst of packaging/image/build-image.sh. OUT_DIR gets serial.txt, journal.txt,
# session.log, report.txt and screen-<seconds>.png. Needs root on arm64 (loop mount, chroot), qemu,
# simg2img and zstd. OVERLAY=1 puts this tree's session units and scripts over the image's, to try a
# change of them without building an image. SECONDS_UP: how long it runs; SESSION_CONF: lines for session.conf, separated by ;.
set -euo pipefail

images=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
up=${SECONDS_UP:-420}
work=$(mktemp -d "$out/work.XXXX")
root=$work/root
mkdir "$root"

unmount() {
	awk -v p="$root" 'index($2, p) == 1 { print $2 }' /proc/mounts | sort -r | while read -r m; do
		umount "$m" || umount -l "$m"
	done
}
trap 'unmount; rm -rf "$work"' EXIT

image=$(find "$images" -name 'vera-*.img.zst' ! -name '*-boot.img.zst')
zstd -dq "$image" -o "$work/root.simg"
simg2img "$work/root.simg" "$work/root.img"
rm "$work/root.simg"
# More room, like the phone's partition: the first boot has to grow the file system.
truncate -s +3G "$work/root.img"

mount -o loop "$work/root.img" "$root"
for d in proc sys dev dev/pts; do mount --bind "/$d" "$root/$d"; done
mount -t tmpfs tmpfs "$root/run"
mv "$root/etc/resolv.conf" "$root/etc/resolv.conf.image"
cp -L /etc/resolv.conf "$root/etc/resolv.conf"
printf '#!/bin/sh\nexit 101\n' > "$root/usr/sbin/policy-rc.d"
chmod 755 "$root/usr/sbin/policy-rc.d"
in_root() {
	env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive chroot "$root" "$@"
}
before=$(ls "$root/usr/lib/modules")
in_root apt-get update -q
# The kernel alone: linux-image-generic also brings the firmware of every PC. Unsigned: the signed one
# is wrapped in a boot program with the device trees of laptops. Its download stays outside.
package=$(in_root apt-cache depends --important linux-image-generic | sed -n 's/^ *Depends: linux-image-\([0-9].*\)/linux-image-unsigned-\1/p' | head -n 1)
mount -t tmpfs tmpfs "$root/var/cache/apt"
in_root apt-get install -y -q --no-install-recommends "$package" || echo "the kernel's hooks failed; going on"
release=$(ls "$root/usr/lib/modules" | grep -vxF "$before")
printf 'virtio_gpu\nvirtio_blk\nvirtio_pci\n' >> "$root/etc/initramfs-tools/modules"
in_root update-initramfs -c -k "$release"
cp "$root/boot/initrd.img-$release" "$work/initrd"
# Ubuntu's kernel is an EFI program that unpacks itself; the machine has no EFI, so unpack it here.
python3 - "$root/boot/vmlinuz-$release" "$work/kernel" <<'EOF'
import struct, subprocess, sys
data = open(sys.argv[1], "rb").read()
while data[56:60] != b"ARM\x64":
    if data[4:8] == b"zimg":
        start, size = struct.unpack("<II", data[8:16])
        tool = data[24:56].split(b"\0")[0].decode().replace("zstd22", "zstd")
        data = data[start:start + size]
    elif data[:2] == b"\x1f\x8b":
        tool = "gzip"
    else:
        sys.exit("no arm64 kernel in " + sys.argv[1])
    data = subprocess.run([tool, "-dc"], input=data, stdout=subprocess.PIPE).stdout
open(sys.argv[2], "wb").write(data)
EOF

# The machine looks at itself shortly before the end, writes it down and switches itself off.
cat > "$root/usr/local/sbin/boot-report" <<'EOF'
#!/bin/sh
exec > /var/log/boot-report.txt 2>&1
run() { echo; echo "### $*"; "$@"; }
run uptime
run cat /proc/cmdline
run systemctl --failed --no-pager
run systemctl list-jobs --no-pager
run systemctl status vera-session.service --no-pager -l -n 40
run systemctl status tessera-session-boost.service --no-pager -l
run systemctl show vera-session.service -p NRestarts -p Result -p ExecMainStatus
run loginctl list-sessions --no-pager
run cat /sys/class/tty/tty0/active
run ls -l /dev/dri /sys/class/drm
run sh -c 'cat /sys/kernel/debug/dri/*/clients'
run sh -c 'cat /sys/kernel/debug/dri/*/state'
run ps axfo pid,user,stat,wchan:20,time,args
run journalctl -b -p warning --no-pager -n 150
run journalctl -b -t tessera-session --no-pager -n 250
journalctl -b --no-pager > /var/log/boot-journal.txt
sync
systemctl poweroff --force
EOF
chmod 755 "$root/usr/local/sbin/boot-report"
cat > "$root/etc/systemd/system/boot-report.service" <<'EOF'
[Unit]
DefaultDependencies=no
After=local-fs.target
[Service]
Type=exec
ExecStart=/bin/sh -c 'sleep SECONDS; exec /usr/local/sbin/boot-report'
EOF
sed -i "s/SECONDS/$up/" "$root/etc/systemd/system/boot-report.service"
mkdir -p "$root/etc/systemd/system/sysinit.target.wants"
ln -s ../boot-report.service "$root/etc/systemd/system/sysinit.target.wants/boot-report.service"
if [ "${OVERLAY:-0}" = 1 ]; then
	tree=$(cd "$(dirname "$0")/.." && pwd)
	files=$tree/packaging/deb/tessera-phone/files
	units=$root/usr/lib/systemd/system
	install -m 644 "$tree/shell/session/vera-session.service" "$units/"
	install -m 755 "$tree/shell/session/tessera-session" "$root/usr/bin/"
	install -m 644 "$files/vera-session.conf" "$units/vera-session.service.d/50-tessera.conf"
	install -m 644 "$files/plymouth-quit.conf" "$units/plymouth-quit.service.d/50-tessera.conf"
	install -m 644 "$files/tessera-session-boost.service" "$units/"
	install -m 755 "$files/tessera-session-boost" "$root/usr/libexec/tessera/"
fi
tr ';' '\n' <<< "${SESSION_CONF:-}" >> "$root/etc/tessera/session.conf"

rm -f "$root/usr/sbin/policy-rc.d" "$root/etc/resolv.conf"
mv "$root/etc/resolv.conf.image" "$root/etc/resolv.conf"
unmount

accel="-accel tcg,thread=multi -cpu max,pauth-impdef=on"
[ -w /dev/kvm ] && accel="-accel kvm -cpu host"
echo "starting: kernel $release, $accel"
# The arguments that decide what is on the screen are the phone's (device.conf).
# shellcheck disable=SC2086
timeout $((up + 600)) qemu-system-aarch64 -M virt,gic-version=max $accel -smp 4 -m 6G \
	-kernel "$work/kernel" -initrd "$work/initrd" \
	-append "root=LABEL=vera-root console=ttyAMA0 console=tty0 quiet splash plymouth.ignore-serial-consoles plymouth.splash=tessera logo.nologo loglevel=3 systemd.show_status=false udev.log_level=3 vt.global_cursor_default=0" \
	-drive "file=$work/root.img,format=raw,if=virtio,cache=unsafe" \
	-device virtio-gpu-pci,xres=1080,yres=2340 -device virtio-keyboard-pci -device virtio-tablet-pci \
	-netdev user,id=n0 -device virtio-net-pci,netdev=n0,romfile= -device virtio-rng-pci \
	-display none -serial "file:$out/serial.txt" -qmp "unix:$work/qmp,server=on,wait=off" &
vm=$!

python3 - "$work/qmp" "$out" "$vm" <<'EOF' || true
# A picture of the screen every 10 seconds, as long as it changes.
import hashlib, json, os, socket, sys, time
path, out, vm = sys.argv[1], sys.argv[2], int(sys.argv[3])
start, last = time.time(), None
time.sleep(3)
s = socket.socket(socket.AF_UNIX)
s.connect(path)
f = s.makefile("rw")
def cmd(name, **args):
    f.write(json.dumps({"execute": name, "arguments": args}) + "\n"); f.flush()
    while True:
        line = f.readline()
        if not line:
            sys.exit()
        if {"return", "error"} & json.loads(line).keys():
            return line
f.readline()
cmd("qmp_capabilities")
while True:
    name = f"{out}/screen-{int(time.time() - start):04}.png"
    answer = cmd("screendump", filename=name, format="png")
    if os.path.exists(name):
        digest = hashlib.sha1(open(name, "rb").read()).digest()
        print(name, "unchanged" if digest == last else "new", flush=True)
        if digest == last:
            os.remove(name)
        last = digest
    else:
        print(answer)
    time.sleep(10)
EOF
wait "$vm" || echo "the machine did not switch itself off"

mount -o loop "$work/root.img" "$root"
cp "$root/var/log/boot-report.txt" "$out/report.txt" || true
cp "$root/var/log/boot-journal.txt" "$out/journal.txt" || journalctl -D "$root/var/log/journal" --no-pager > "$out/journal.txt" || true
cp "$root"/home/user/.local/state/tessera/session.log* "$out/" || true
df -h "$root" || true
