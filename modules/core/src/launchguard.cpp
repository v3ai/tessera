// SPDX-License-Identifier: GPL-3.0-or-later
#include "launchguard.h"

#include <QFileInfo>
#include <QHash>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>

namespace {

constexpr int kMaxDepth = 12;

using Words = QStringList;

QSet<QString> set(std::initializer_list<const char *> l)
{
    QSet<QString> s;
    for (const char *x : l)
        s.insert(QString::fromLatin1(x));
    return s;
}

const QSet<QString> &shells()
{
    static const QSet<QString> s = set({"sh", "bash", "dash", "ash", "zsh", "ksh", "mksh", "yash", "posh", "fish", "su"});
    return s;
}

const QSet<QString> &terminals()
{
    static const QSet<QString> s = set({"foot", "footclient", "kgx", "gnome-terminal", "gnome-console", "xterm",
                                        "uxterm", "alacritty", "kitty", "konsole", "qterminal", "lxterminal",
                                        "xfce4-terminal", "terminator", "tilix", "wezterm", "st", "urxvt", "rxvt",
                                        "sakura", "terminology", "mate-terminal", "ptyxis", "blackbox",
                                        "xdg-terminal-exec", "x-terminal-emulator"});
    return s;
}

// Programs whose only job is to power off, reboot, halt or suspend.
const QSet<QString> &powerPrograms()
{
    static const QSet<QString> s = set({"poweroff", "reboot", "shutdown", "halt", "openrc-shutdown", "pm-suspend",
                                        "pm-hibernate", "pm-suspend-hybrid", "zzz", "ZZZ", "s6-poweroff",
                                        "s6-reboot", "s6-halt", "systemd-sleep"});
    return s;
}

// systemctl / loginctl verbs that end or suspend the running system.
const QSet<QString> &powerVerbs()
{
    static const QSet<QString> s = set({"poweroff", "reboot", "halt", "kexec", "suspend", "hibernate", "hybrid-sleep",
                                        "suspend-then-hibernate", "soft-reboot", "sleep", "emergency", "rescue"});
    return s;
}

// Prefix commands that run the rest of their arguments, and their options that take a separate value.
struct Wrapper {
    QSet<QString> valueOptions;
    int positionalsBeforeCommand = 0; // timeout DURATION, chrt PRIORITY, taskset MASK
};

const QHash<QString, Wrapper> &wrappers()
{
    static const QHash<QString, Wrapper> w = {
        {QStringLiteral("nohup"), {}},
        {QStringLiteral("setsid"), {}},
        {QStringLiteral("exec"), {set({"-a"}), 0}},
        {QStringLiteral("command"), {}},
        {QStringLiteral("builtin"), {}},
        {QStringLiteral("time"), {set({"-f", "--format", "-o", "--output"}), 0}},
        {QStringLiteral("nice"), {set({"-n", "--adjustment"}), 0}},
        {QStringLiteral("ionice"), {set({"-c", "--class", "-n", "--classdata"}), 0}},
        {QStringLiteral("stdbuf"), {set({"-i", "-o", "-e", "--input", "--output", "--error"}), 0}},
        {QStringLiteral("timeout"), {set({"-s", "--signal", "-k", "--kill-after"}), 1}},
        {QStringLiteral("chrt"), {set({"-T", "--sched-runtime", "-P", "--sched-period", "-D", "--sched-deadline"}), 1}},
        {QStringLiteral("taskset"), {{}, 1}},
        {QStringLiteral("sudo"), {set({"-u", "--user", "-g", "--group", "-p", "--prompt", "-C", "--close-from", "-h",
                                       "--host", "-r", "--role", "-t", "--type", "-U", "--other-user", "-D",
                                       "--chdir", "-R", "--chroot", "-T", "--command-timeout"}),
                                  0}},
        {QStringLiteral("doas"), {set({"-u", "-C"}), 0}},
        {QStringLiteral("pkexec"), {set({"--user"}), 0}},
        {QStringLiteral("systemd-run"),
         {set({"-u", "--unit", "-p", "--property", "--description", "--slice", "-E", "--setenv", "--uid", "--gid",
               "--nice", "--working-directory", "-M", "--machine", "-H", "--host", "--on-active", "--on-boot",
               "--on-startup", "--on-unit-active", "--on-unit-inactive", "--on-calendar", "--timer-property",
               "--path-property", "--socket-property", "--service-type", "--slice-inherit"}),
          0}},
        {QStringLiteral("systemd-inhibit"), {set({"--what", "--who", "--why", "--mode"}), 0}},
        {QStringLiteral("flatpak-spawn"), {set({"--env", "--directory", "--forward-fd"}), 0}},
        {QStringLiteral("dbus-run-session"), {set({"--config-file", "--dbus-daemon"}), 0}},
        {QStringLiteral("dbus-launch"), {set({"--config-file"}), 0}},
        {QStringLiteral("xargs"), {set({"-a", "-d", "-E", "-I", "-L", "-n", "-P", "-s"}), 0}},
        {QStringLiteral("unshare"), {}},
        {QStringLiteral("firejail"), {}},
        {QStringLiteral("strace"), {set({"-e", "-o", "-p", "-s", "-u"}), 0}},
    };
    return w;
}

// BusyBox and toybox pick the applet from the name they were started as.
bool multiCall(const QString &name)
{
    return name == QLatin1String("busybox") || name == QLatin1String("toybox");
}

bool isAssignment(const QString &w)
{
    static const QRegularExpression re(QStringLiteral("^[A-Za-z_][A-Za-z0-9_]*="));
    return re.match(w).hasMatch();
}

bool isProgram(const QString &word)
{
    if (word.isEmpty() || word.startsWith(QLatin1Char('-')))
        return false;
    if (word.contains(QLatin1Char('/')))
        return QFileInfo(word).isExecutable() && QFileInfo(word).isFile();
    return !QStandardPaths::findExecutable(word).isEmpty();
}

// The file names `program` goes by: its own and those along its symlink chain
// (/usr/local/bin/off -> /usr/sbin/poweroff -> /usr/bin/systemctl gives off, poweroff, systemctl).
QStringList programNames(const QString &program)
{
    QStringList names{QFileInfo(program).fileName()};
    QString path = program;
    if (!path.contains(QLatin1Char('/')))
        path = QStandardPaths::findExecutable(program);
    for (int i = 0; i < 8 && !path.isEmpty(); ++i) {
        const QFileInfo fi(path);
        if (!fi.isSymLink())
            break;
        path = fi.symLinkTarget();
        const QString n = QFileInfo(path).fileName();
        if (!n.isEmpty() && !names.contains(n))
            names << n;
    }
    return names;
}

// Shell word splitting good enough to find commands: quotes ('...', "..."), backslash escapes, and
// command separators (; & | newline, ( ) { } and backticks) outside quotes start a new command.
QList<Words> shellCommands(const QString &script)
{
    QList<Words> out;
    Words cur;
    QString word;
    bool have = false;
    enum { Normal, Single, Double } state = Normal;
    auto endWord = [&] {
        if (have)
            cur << word;
        word.clear();
        have = false;
    };
    auto endCommand = [&] {
        endWord();
        if (!cur.isEmpty())
            out << cur;
        cur.clear();
    };
    for (int i = 0; i < script.size(); ++i) {
        const QChar c = script.at(i);
        switch (state) {
        case Single:
            if (c == QLatin1Char('\''))
                state = Normal;
            else
                word += c;
            break;
        case Double:
            if (c == QLatin1Char('"'))
                state = Normal;
            else if (c == QLatin1Char('\\') && i + 1 < script.size())
                word += script.at(++i);
            else
                word += c;
            break;
        case Normal:
            if (c == QLatin1Char('\''))
                state = Single, have = true;
            else if (c == QLatin1Char('"'))
                state = Double, have = true;
            else if (c == QLatin1Char('\\') && i + 1 < script.size())
                word += script.at(++i), have = true;
            else if (c.isSpace() && c != QLatin1Char('\n'))
                endWord();
            else if (QStringLiteral(";&|\n(){}`").contains(c)) {
                if (c == QLatin1Char('(') && word.endsWith(QLatin1Char('$')))
                    word.chop(1);
                endCommand();
            } else if (c == QLatin1Char('#') && !have) {
                while (i + 1 < script.size() && script.at(i + 1) != QLatin1Char('\n'))
                    ++i; // comment
            } else {
                word += c;
                have = true;
            }
            break;
        }
    }
    endCommand();
    return out;
}

QString judge(const Words &argv, int depth);

QString judgeScript(const QString &script, int depth)
{
    if (script.contains(QLatin1String("/sys/power/state")))
        return QStringLiteral("write to /sys/power/state");
    if (script.contains(QLatin1String("sysrq-trigger")))
        return QStringLiteral("write to /proc/sysrq-trigger");
    static const QSet<QString> keywords = set({"if", "then", "else", "elif", "fi", "do", "done", "while", "until",
                                               "!", "{", "}", "case", "esac", "in"});
    for (Words cmd : shellCommands(script)) {
        while (!cmd.isEmpty() && (keywords.contains(cmd.first()) || isAssignment(cmd.first())))
            cmd.removeFirst();
        const QString r = judge(cmd, depth + 1);
        if (!r.isEmpty())
            return r;
    }
    return {};
}

// First argument that is not an option; options in `valueOptions` swallow the next argument.
int firstOperand(const Words &args, int from, const QSet<QString> &valueOptions)
{
    int i = from;
    while (i < args.size()) {
        const QString &a = args.at(i);
        if (a == QLatin1String("--"))
            return i + 1;
        if (!a.startsWith(QLatin1Char('-')) || a == QLatin1String("-"))
            return i;
        i += (valueOptions.contains(a) && !a.contains(QLatin1Char('='))) ? 2 : 1;
    }
    return i;
}

QStringList operands(const Words &args)
{
    QStringList out;
    for (const QString &a : args)
        if (!a.startsWith(QLatin1Char('-')))
            out << a;
    return out;
}

QString judgeSystemctl(const QString &name, const Words &args)
{
    static const QSet<QString> startVerbs = set({"start", "isolate", "restart", "try-restart", "reload-or-restart",
                                                 "try-reload-or-restart", "enqueue-marked-jobs"});
    static const QRegularExpression target(QStringLiteral(
        "^(systemd-)?(poweroff|reboot|halt|kexec|suspend|hibernate|hybrid-sleep|suspend-then-hibernate|sleep|"
        "soft-reboot|ctrl-alt-del|exit|emergency|rescue)(\\.target|\\.service)?$"));
    const QStringList ops = operands(args);
    for (const QString &o : ops)
        if (powerVerbs().contains(o))
            return name + QLatin1Char(' ') + o;
    if (!ops.isEmpty() && startVerbs.contains(ops.first()))
        for (const QString &u : ops.mid(1))
            if (target.match(u).hasMatch())
                return name + QLatin1Char(' ') + ops.first() + QLatin1Char(' ') + u;
    return {};
}

QString judgeDbus(const QString &name, const Words &args)
{
    static const QRegularExpression method(QStringLiteral(
        "(^|[.\\s/])(PowerOff|Reboot|Halt|Suspend|Hibernate|HybridSleep|SuspendThenHibernate|Sleep|KExec|SoftReboot)"
        "(WithFlags)?$"));
    const QString all = args.join(QLatin1Char(' '));
    if (!all.contains(QLatin1String("login1"), Qt::CaseInsensitive)
        && !all.contains(QLatin1String("systemd1"), Qt::CaseInsensitive))
        return {};
    for (const QString &a : args) {
        const auto m = method.match(a);
        if (m.hasMatch())
            return name + QStringLiteral(" call ") + m.captured(2);
    }
    return {};
}

QString judgeProgram(const QString &name, const Words &args, int depth)
{
    if (powerPrograms().contains(name))
        return name;
    if (name == QLatin1String("kexec")) {
        for (const QString &a : args)
            if (a == QLatin1String("-e") || a == QLatin1String("--exec") || a == QLatin1String("-f")
                || a == QLatin1String("--force"))
                return name + QLatin1Char(' ') + a;
        return {};
    }
    if (name == QLatin1String("telinit") || name == QLatin1String("init")) {
        const QStringList ops = operands(args);
        if (!ops.isEmpty() && (ops.first() == QLatin1String("0") || ops.first() == QLatin1String("6")))
            return name + QLatin1Char(' ') + ops.first();
        return {};
    }
    if (name == QLatin1String("systemctl") || name == QLatin1String("loginctl"))
        return judgeSystemctl(name, args);
    if (name == QLatin1String("dbus-send") || name == QLatin1String("gdbus") || name == QLatin1String("busctl")
        || name.startsWith(QLatin1String("qdbus")))
        return judgeDbus(name, args);
    if (multiCall(name))
        return judge(args, depth + 1);
    if (name == QLatin1String("eval"))
        return judgeScript(args.join(QLatin1Char(' ')), depth);
    if (name == QLatin1String("env")) {
        int i = 0;
        static const QSet<QString> envValue = set({"-u", "--unset", "-C", "--chdir", "-S", "--split-string"});
        while (i < args.size()) {
            const QString &a = args.at(i);
            if (a == QLatin1String("--")) {
                ++i;
                break;
            }
            if (a == QLatin1String("-S") || a == QLatin1String("--split-string")) {
                // env -S "cmd args": the string is a command line of its own.
                if (i + 1 < args.size())
                    return judgeScript(QStringList(args.mid(i + 1)).join(QLatin1Char(' ')), depth);
                return {};
            }
            if (a.startsWith(QLatin1String("--split-string=")))
                return judgeScript(a.mid(15) + QLatin1Char(' ') + QStringList(args.mid(i + 1)).join(QLatin1Char(' ')),
                                   depth);
            if (a.startsWith(QLatin1Char('-')) && a != QLatin1String("-")) {
                i += envValue.contains(a) ? 2 : 1;
                continue;
            }
            if (isAssignment(a)) {
                ++i;
                continue;
            }
            break;
        }
        return judge(args.mid(i), depth + 1);
    }
    if (shells().contains(name)) {
        for (int i = 0; i < args.size(); ++i) {
            const QString &a = args.at(i);
            const bool shortC = a.startsWith(QLatin1Char('-')) && !a.startsWith(QLatin1String("--"))
                && a.contains(QLatin1Char('c'));
            if (shortC || a == QLatin1String("--command")) {
                if (i + 1 < args.size())
                    return judgeScript(args.at(i + 1), depth);
                return {};
            }
            if (a.startsWith(QLatin1String("--command=")))
                return judgeScript(a.mid(10), depth);
        }
        return {};
    }
    if (terminals().contains(name)) {
        static const QSet<QString> markers = set({"-e", "-x", "--", "--command", "--exec", "--execute"});
        for (int i = 0; i < args.size(); ++i) {
            if (!markers.contains(args.at(i)))
                continue;
            const Words rest = args.mid(i + 1);
            if (rest.size() == 1 && rest.first().contains(QLatin1Char(' ')))
                return judgeScript(rest.first(), depth);
            return judge(rest, depth + 1);
        }
        // foot / footclient / xdg-terminal-exec: the command follows the options.
        static const QSet<QString> footValue = set({"-c", "--config", "-T", "--title", "-a", "--app-id", "-D",
                                                    "--working-directory", "-o", "--override", "-f", "--font",
                                                    "-t", "--term", "-w", "--window-size-pixels", "-W",
                                                    "--window-size-chars", "-d", "--log-level", "-l",
                                                    "--log-colorize", "-s", "--server-socket"});
        return judge(args.mid(firstOperand(args, 0, footValue)), depth + 1);
    }
    const auto w = wrappers().constFind(name);
    if (w != wrappers().cend()) {
        int i = firstOperand(args, 0, w->valueOptions);
        while (i < args.size() && isAssignment(args.at(i)))
            ++i; // sudo VAR=value cmd
        i += w->positionalsBeforeCommand;
        // An option we do not know may have taken a value, so the word found may be that value: go on
        // until a word that is an installed program (never into the program's own arguments:
        // "nohup app reboot" passes "reboot" to app).
        for (int j = i; j < args.size(); ++j) {
            if (const QString r = judge(args.mid(j), depth + 1); !r.isEmpty())
                return r;
            if (isProgram(args.at(j)))
                break;
        }
        // ... and the words before it.
        for (int j = 0; j < qMin(i, int(args.size())); ++j)
            if (const QString r = judge(args.mid(j), depth + 1); !r.isEmpty())
                return r;
        return {};
    }
    return {};
}

QString judge(const Words &argvIn, int depth)
{
    if (depth > kMaxDepth)
        return {};
    Words argv = argvIn;
    while (!argv.isEmpty() && isAssignment(argv.first()))
        argv.removeFirst();
    if (argv.isEmpty() || argv.first().isEmpty())
        return {};
    const Words args = argv.mid(1);
    const QStringList names = programNames(argv.first());
    for (int i = 0; i < names.size(); ++i) {
        // A multi-call binary reached through a symlink (/bin/sh -> /bin/busybox on systems
        // built on BusyBox) runs the applet named by argv[0], the link's own name, which is judged
        // already: its first argument is not an applet name. Only "busybox reboot" runs reboot.
        if (i > 0 && multiCall(names.at(i)))
            continue;
        if (const QString r = judgeProgram(names.at(i), args, depth); !r.isEmpty())
            return r;
    }
    return {};
}

} // namespace

namespace LaunchGuard {

QString powerCommand(const QStringList &argv)
{
    return judge(argv, 0);
}

QString quoteArgv(const QStringList &argv)
{
    QStringList out;
    for (const QString &a : argv) {
        if (!a.isEmpty() && !a.contains(QLatin1Char(' ')) && !a.contains(QLatin1Char('"'))
            && !a.contains(QLatin1Char('\'')) && !a.contains(QLatin1Char('\\')) && !a.contains(QLatin1Char('\n'))) {
            out << a;
            continue;
        }
        QString q = a;
        q.replace(QLatin1Char('\\'), QLatin1String("\\\\"));
        q.replace(QLatin1Char('"'), QLatin1String("\\\""));
        q.replace(QLatin1Char('\n'), QLatin1String("\\n"));
        out << QLatin1Char('"') + q + QLatin1Char('"');
    }
    return out.join(QLatin1Char(' '));
}

} // namespace LaunchGuard
