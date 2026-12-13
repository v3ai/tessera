# Session, boot splash and device tuning

What `tessera` and `tessera-phone` set up on a phone beyond the packages themselves, why, and how
to check it there. The files are in `packaging/deb/tessera-phone/files/` (where each one is
installed is in its first lines and in `debian/rules`) and `shell/session/`. The operating system
below it is described in [OS-BASE.md](OS-BASE.md).

## Session

`vera-session.service` (system unit, `shell/session/`) runs `/usr/bin/tessera-session` as `user`
on tty7. `PAMName=login` gives it a logind session on seat0, as a login at a console would, but
nothing asks for a password: the shell has its own lock screen.

**Where the processes are.** pam_systemd moves the session out of the service into
`/user.slice/user-1000.slice/session-<N>.scope`, with a new N on every start. The cgroup
`/system.slice/vera-session.service` is empty while the session runs. So `CPUWeight=` and the
like on the service do nothing; `tessera-session-boost` sets them on the scope after each start,
and `tessera-boostd` takes the scope from the process that connects to it.

`tessera-session` gives the eglfs/KMS variables to the `tessera` process only and picks the
Wayland socket (`wayland-N`). Once the socket is up it

1. exports the client environment (`WAYLAND_DISPLAY`, `XDG_CURRENT_DESKTOP=Tessera`,
   `XDG_SESSION_TYPE=wayland`, `QT_QPA_PLATFORM=wayland`, ...) to D-Bus activation and
   systemd --user, never `QT_QPA_EGLFS_*`;
2. starts `tessera-session.target` (user unit), which `BindsTo=graphical-session.target`.
   Without that target `xdg-desktop-portal` refuses to start. The target also pulls in the
   portal (backend `gtk`, see `tessera-portals.conf`) and `tessera-xwayland.service`, which
   publishes `DISPLAY` for X11 apps.

When tessera exits, the target is stopped and the variables are removed again.

```sh
sudo systemctl restart vera-session            # restart the session
loginctl session-status                        # Seat: seat0; vc7, State: active
systemctl --user status tessera-session.target graphical-session.target xdg-desktop-portal
systemctl --user show-environment              # WAYLAND_DISPLAY, XDG_CURRENT_DESKTOP, DISPLAY
```

### Logs

- `~/.local/state/tessera/session.log`: the shell and the session script, this session;
  `session.log.old` is the session before it. `TESSERA_SESSION_LOG=0` in
  `/etc/tessera/session.conf` turns the file off.
- `journalctl -b -t tessera-session`: the same, with times. `journalctl -b -u vera-session`:
  starts, stops and crashes.
- Apps log to the journal under their own name: `journalctl -b -t <program>`.
- The script writes a warning when `LIBGL_ALWAYS_SOFTWARE`, `QT_QUICK_BACKEND`,
  `QSG_RHI_PREFER_SOFTWARE_RENDERER`, `GALLIUM_DRIVER` or `MESA_LOADER_DRIVER_OVERRIDE` is set:
  any of them can put the shell and every app on the CPU.

## Boot splash

From power-on to the Home Screen:

1. **Bootloader**: the maker's logo and the "unlocked" warning. They are in firmware partitions;
   we do not touch them.
2. **Kernel**: nothing; `logo.nologo` keeps the kernel's boot logo off the framebuffer console.
3. **initramfs**: plymouth starts with our theme, the "Vera" wordmark on black. It fades in once
   and stays still. Ordinary progress messages are not drawn; a message appears under the
   wordmark once its status is a warning (yellow) or an error (red), and password prompts are
   always shown.
4. **Root file system**: the same plymouth goes on until the session starts. `plymouth-quit` is
   told to leave the last frame on the screen (`--retain-splash`), so there is no text console
   between the splash and the shell's first frame.
5. **Shutdown and reboot** show the same theme.

The theme is `/usr/share/plymouth/themes/tessera/` (`tessera.script`, `wordmark.png`; the image is
rendered from `packaging/branding/` by `packaging/branding/render.sh`). `tessera-phone` makes it
the default with the alternative `default.plymouth`, which plymouth's initramfs hook follows, and
triggers `update-initramfs`. The new initramfs reaches the phone's boot partition when the boot
image is written again.

### Quiet boot

These belong in `CMDLINE` of the phone's `device.conf`:

```
quiet splash plymouth.splash=tessera plymouth.ignore-serial-consoles logo.nologo loglevel=3 systemd.show_status=false rd.systemd.show_status=false udev.log_level=3 rd.udev.log_level=3 vt.global_cursor_default=0
```

- `splash`: plymouth does not start without it. `plymouth.ignore-serial-consoles`: with a
  `console=tty<serial port>` on the command line it would show text instead of the theme.
- `loglevel=3`: only critical kernel messages on the screen. `60-tessera.conf` (sysctl) keeps it
  so after boot. `systemd.show_status=false`, `udev.log_level=3`: no status lines.
- `vt.global_cursor_default=0`: no blinking cursor.

Everything is still logged (`dmesg`, `journalctl -b`). `sudo dmesg -n 7` brings kernel messages
back to the screen until the next boot. Check: `cat /proc/cmdline`,
`update-alternatives --query default.plymouth`.

## Device tuning

| Change | File | Why |
|---|---|---|
| Touch boost: `cpu.uclamp.min` 20 % for the session's scope | `vera-session.conf`, `tessera-session-boost` | The kernel has no input boost. After idle, schedutil's load average starts near zero, so the first frames of a gesture run on the idle clock for tens of milliseconds until it climbs (half-life 32 ms). With uclamp (`CONFIG_UCLAMP_TASK_GROUP`) any runnable thread of the compositor or an app counts as at least 20 % of the capacity: its core runs faster at once, and the scheduler picks a core that fits. An idle session has no runnable threads, so this costs nothing at rest. `user.slice` and `user-1000.slice` are raised too (a child's floor is capped by its parent's); what else is in them keeps requesting 0. |
| Interaction and launch boost: 40 % while a finger is down, 60 % for up to 1.5 s of an app launch; optionally a GPU floor | `shell/boostd/tessera-boostd.c`, `tessera-boost.socket`, `tessera-boost.service`, `boost.conf`; shell side `shell/src/interactionboost.*` | See below. |
| `CPUWeight=400` for `user.slice`, and for the session's scope | `user-slice.conf`, `tessera-session-boost` | When the CPUs are contended (apt and its triggers, `update-initramfs`, ...) the user's slice gets four times the share of the system services, and in it the session four times the share of the user's other units. Nothing is reniced: apps would inherit the nice value. |
| `ManagedOOMPreference=avoid` for the session's scope | `tessera-session-boost` | The session is one cgroup. If `systemd-oomd` is installed, it should pick any other first. (It is not by default: here it would mostly kill the sound server for the memory an app uses. The kernel's OOM killer prefers apps over the shell, see `AppModel`.) |
| Transparent huge pages `always` -> `madvise` | `tmpfiles.conf` | Some phone kernels are built with `always`: every large anonymous mapping of the shell and of each app is backed by 2 MB pages, zeroed in one go on first touch (stalls while apps start) and inflating resident memory. |
| GPU devfreq polling 50 ms -> 25 ms | `70-tessera.rules` | msm's `simple_ondemand` then follows the start of an animation within about two frames. It restores the last clock when the GPU wakes, so this only shortens the first ramp. |
| `/dev/udmabuf` for the session user (`uaccess`) | `70-tessera.rules` | libcamera's software ISP allocates its buffers there. Check: `getfacl /dev/udmabuf` shows `user:user:rw-`. |
| Compressed swap: 150 % of RAM, zstd, `vm.swappiness=180`, `vm.page-cluster=0` | `zram.conf`, `sysctl.conf` | Idle apps' memory is compressed instead of written to flash storage. |
| journald: 256 MB, 32 MB files, 48 MB in `/run` | `journald.conf` | Smaller files keep rotation, vacuuming and the boot-time flush short, so journald does not stall services that log through it. |
| No mDNS daemon | not a dependency; `tessera.preset` | Nothing in Vera uses it, and it wakes on every multicast packet on Wi-Fi. |
| ModemManager `--test-quick-suspend-resume` | `modemmanager.conf` | A call or message that wakes the phone is handled without probing the modem again. |
| `HandlePowerKey=ignore` | `logind.conf` | The shell handles the key. Without the shell it must not turn the phone off. |

Left as they are, on purpose: Qt's threaded render loop with vsync and atomic KMS; the schedutil
governor; the kernel's I/O scheduler.

### Interaction and launch boost

The flat 20 % floor still leaves the first frames of a gesture or launch at a low clock. The shell
sends one-line verbs (`launch`, `idle`, `touch`, `release`, `animating <ms>`) to a small root
helper on `/run/tessera-boost.sock` (socket-activated, mode 0600, owned by uid 1000). The helper
maps them to the levels in `/etc/tessera/boost.conf` and never takes a path or a value from the
client.

Safety:

- Every boost expires by itself (hard cap 2 s; the shell renews it every 0.8 s only while the
  finger moves, for at most 30 s of one touch; screen off or lock end it).
- The old values are put back when the last boost lapses, when the shell's connection closes, on
  stop, and after a crash of the helper (`ExecStopPost=... --restore`, from
  `/run/tessera-boost/state`). A boost never lowers a value.
- Only the shell may connect: the peer's uid must be `UID` and `/proc/<pid>/exe` `SHELL_EXE`, at
  most 2 connections, 64-byte lines, 8 bad lines drop the client.
- The cgroup is the one the connected process runs in (`/proc/<pid>/cgroup`); paths with `..` or
  characters systemd does not use are refused. `CGROUP=` overrides it.
- The unit is sandboxed: only `/sys/fs/cgroup` and `/sys/devices` are writable for it.

The GPU part is off by default: measurements (GitHub issue #20) show the shell is CPU-bound, with
the GPU load under about 36 % at its lowest clock almost all the time. `GPU_BOOST=mid` switches it
on to experiment. After an edit of `boost.conf`: `sudo systemctl restart tessera-boost.service`.

```sh
# Disable (the shell's calls become no-ops; nothing stays boosted)
sudo systemctl disable --now tessera-boost.socket tessera-boost.service
#   or only the shell side: TESSERA_BOOST_SOCKET=off in /etc/tessera/session.conf
```

If the session user is not uid 1000: `systemctl edit tessera-boost.socket` (`[Socket]`, an empty
`SocketUser=`, then `SocketUser=<name>`), `UID=` in `boost.conf`, and `User=` of `vera-session`.

### Check on the phone

Package upgrades never restart the session; new settings apply at the next boot.

```sh
# The session's cgroup, CPU weight, touch boost
cg=/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/$(pidof tessera)/cgroup); echo $cg
cat $cg/cpu.weight /sys/fs/cgroup/user.slice/cpu.weight            # 400 400
cat $cg/cpu.uclamp.min /sys/fs/cgroup/user.slice/cpu.uclamp.min    # 20.00 20.00
journalctl -b -u vera-session | grep tessera-session-boost
# While a finger is on the screen: 40, about 0.3 s after release 20; an app launch: 60
watch -n 0.1 cat $cg/cpu.uclamp.min
journalctl -b -u tessera-boost                                     # "ready: cpu 60/40 %, ..."
watch -n 0.2 cat /sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq

cat /sys/kernel/mm/transparent_hugepage/enabled                    # always [madvise] never
cat /sys/class/devfreq/*.gpu/polling_interval                      # 25
zramctl; sysctl vm.swappiness
journalctl --disk-usage                                            # <= 256M
systemd-analyze critical-chain vera-session.service

# Apps render on the GPU (an fd with GPU time; software-rendered apps have none)
for p in $(pidof tessera) $(pgrep tessera-app); do
    echo "$p $(cat /proc/$p/comm): $(grep -h drm-engine-gpu /proc/$p/fdinfo/* 2>/dev/null | head -1)"
done
# Renderer and render loop: QSG_INFO=1 in /etc/tessera/session.conf, restart the session, then
grep -i -e renderer -e "render loop" ~/.local/state/tessera/session.log
```

To undo one change, put an empty file of the same name in `/etc` (`/etc/tmpfiles.d/`,
`/etc/udev/rules.d/`, `/etc/systemd/journald.conf.d/`, ...): it replaces the one in `/usr/lib`.

## Network

- **USB**: when the port can act as a device, udev starts `tessera-usb-network.service`: a USB
  network card (NCM), `172.16.42.1` on the phone's `usb0`, and a DHCP server that gives the
  computer an address and nothing else, so the computer keeps its own internet connection.
  NetworkManager leaves `usb0` alone.
- **Firewall**: `/etc/tessera/nftables.conf`, loaded by `nftables.service` at boot. Connections
  from outside are dropped, except SSH, DHCP and DNS on `usb0`, and DHCP and DNS on Wi-Fi for the
  clients of the phone's own hotspot. Check: `sudo nft list table inet tessera`.
- **NetworkManager** (`/etc/NetworkManager/conf.d/50-tessera.conf`): random address while
  scanning, a random but stable one per Wi-Fi network, the host name stays the phone's own.
  Wi-Fi is preferred over mobile data by its lower route metric.

## Time

Some phones have no usable clock chip: they boot with the last saved time. `systemd-timesyncd`
corrects it once online. `tessera-time-sync` (a NetworkManager dispatcher script) makes that quick
and robust: when a connection comes up it restarts timesyncd, after 25 s without an answer takes
the time from the `Date:` header of an HTTPS response (networks that block NTP), and then asks a
geo-IP service for the time zone unless `datetime.autoZone` is off in the user's settings. The
service sees the phone's public address; the switch "Set Time Zone Automatically" turns that off.
It does nothing while "Set Automatically" is off. `/run/tessera-time/state` says what it did.
A polkit rule lets the user of the active session set clock and time zone without a password.

## Camera

Phone sensors go through the kernel's CAMSS driver and libcamera's software ISP. The sensor
drivers and device tree nodes come with the phone's kernel (`packaging/kernel/`).
`packaging/deb/libcamera` is Ubuntu's libcamera with our patches (sensor helpers and properties)
and tuning files. Without those two the picture starts dark and green and takes seconds to settle.

What each tuning value is and how sure it is, the check on the phone
(`/usr/share/tessera/camera/fp4-camera-check.sh`) and the calibration plan are in
`apps/camera/README.md`. The test `packaging.libcamera_tuning` checks the tuning files and
patches.

## Tests

Shell tests with fakes for tessera, systemctl, D-Bus, the cgroup tree and the network. They run on
any Linux computer and in ctest (`shell.session_env`, `shell.session_qpa`, `packaging.*`):

```sh
sh shell/session/tests/session_env_test.sh shell/session
sh packaging/tests/session_boost_test.sh packaging/deb/tessera-phone/files/tessera-session-boost
sh packaging/tests/boostd_test.sh shell/boostd/tessera-boostd.c
sh packaging/tests/time_sync_test.sh packaging/deb/tessera-phone/files/tessera-time-sync
python3 -I packaging/tests/libcamera_tuning_test.py packaging/deb/libcamera
```
