// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>

// Shutdown safeguard for everything the shell starts (AppModel launches, desktop actions, URL
// handlers, --exec dev commands). The shell must never power off, reboot, halt or suspend the
// phone by starting a program: only the power module's slide-to-power-off does that, through
// logind (org.freedesktop.login1.Manager.PowerOff), never through a process.
//
// powerCommand() looks through the usual wrappers before judging the program:
//   env [-i] [-u NAME] [VAR=value ...] cmd, sh|bash|dash|ash|zsh|ksh|mksh -c "script" (every command
//   of the script, split at ; && || | & newlines and $( ), sudo/doas/pkexec/nohup/setsid/nice/ionice/
//   stdbuf/timeout/systemd-run/flatpak-spawn/busybox, and terminals started with -e / -- / foot cmd.
// and refuses:
//   poweroff, reboot, shutdown, halt, kexec -e, telinit/init 0|6, openrc-shutdown, pm-suspend*, zzz;
//   systemctl {poweroff,reboot,halt,kexec,suspend,hibernate,hybrid-sleep,suspend-then-hibernate,
//              soft-reboot,sleep,emergency,rescue} and systemctl start|isolate <one of those>.target;
//   loginctl {poweroff,reboot,halt,suspend,hibernate,hybrid-sleep,suspend-then-hibernate,sleep};
//   dbus-send/gdbus/busctl/qdbus calls of login1/systemd1 PowerOff/Reboot/Halt/Suspend/Hibernate/KExec;
//   shell scripts that write /sys/power/state or /proc/sysrq-trigger.
// Program names are matched on their file name ("/usr/sbin/poweroff" is "poweroff") and, for a
// symlink, on the file name of its target too. A link to busybox/toybox (sh, echo, cat, nohup on
// systems that use it) is the applet of its own name: "echo reboot" is echo, never "busybox reboot".
namespace LaunchGuard {

// "" when argv is fine to start, otherwise a short description of the power action found
// (e.g. "systemctl poweroff"), for the log and launchFailed().
QString powerCommand(const QStringList &argv);

// argv quoted for a log line: arguments with spaces or quotes in "..." with \" and \\ escaped.
QString quoteArgv(const QStringList &argv);

} // namespace LaunchGuard
