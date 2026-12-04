// SPDX-License-Identifier: GPL-3.0-or-later
#include "desktopentry.h"

#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QLocale>
#include <QStandardPaths>
#include <QTextStream>

static QString unescapeValue(const QString &v)
{
    QString out;
    out.reserve(v.size());
    for (int i = 0; i < v.size(); ++i) {
        const QChar c = v.at(i);
        if (c == QLatin1Char('\\') && i + 1 < v.size()) {
            const QChar n = v.at(++i);
            switch (n.unicode()) {
            case 's': out += QLatin1Char(' '); break;
            case 'n': out += QLatin1Char('\n'); break;
            case 't': out += QLatin1Char('\t'); break;
            case 'r': out += QLatin1Char('\r'); break;
            case '\\': out += QLatin1Char('\\'); break;
            default: out += QLatin1Char('\\'); out += n; break; // keep (e.g. "\;" in lists)
            }
        } else {
            out += c;
        }
    }
    return out;
}

static QStringList splitList(const QString &v)
{
    QStringList out;
    QString cur;
    for (int i = 0; i < v.size(); ++i) {
        const QChar c = v.at(i);
        if (c == QLatin1Char('\\') && i + 1 < v.size() && v.at(i + 1) == QLatin1Char(';')) {
            cur += QLatin1Char(';');
            ++i;
        } else if (c == QLatin1Char(';')) {
            if (!cur.isEmpty())
                out << cur;
            cur.clear();
        } else {
            cur += c;
        }
    }
    if (!cur.isEmpty())
        out << cur;
    return out;
}

DesktopEntry DesktopEntry::parse(const QString &path, const QString &id, const QString &localeIn)
{
    DesktopEntry e;
    e.path = path;
    e.id = id;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return e;

    const QString locale = localeIn.isEmpty() ? QLocale::system().name() : localeIn; // "de_DE"
    const QString lang = locale.section(QLatin1Char('_'), 0, 0);
    // key -> (priority, value). priority: 3 exact locale, 2 lang, 1 unlocalized
    using Values = QHash<QString, QPair<int, QString>>;
    Values values;
    QHash<QString, Values> actionValues; // action id -> its group's values

    QTextStream in(&f);
    Values *group = nullptr;
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        if (line.startsWith(QLatin1Char('['))) {
            static const QLatin1String actionPrefix("[Desktop Action ");
            if (line == QLatin1String("[Desktop Entry]"))
                group = &values;
            else if (line.startsWith(actionPrefix) && line.endsWith(QLatin1Char(']')))
                group = &actionValues[line.mid(actionPrefix.size(), line.size() - actionPrefix.size() - 1).trimmed()];
            else
                group = nullptr;
            continue;
        }
        if (!group)
            continue;
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq <= 0)
            continue;
        QString key = line.left(eq).trimmed();
        const QString value = line.mid(eq + 1).trimmed();
        int prio = 1;
        const int br = key.indexOf(QLatin1Char('['));
        if (br > 0 && key.endsWith(QLatin1Char(']'))) {
            const QString loc = key.mid(br + 1, key.size() - br - 2);
            key = key.left(br);
            const QString locNoMod = loc.section(QLatin1Char('@'), 0, 0);
            if (locNoMod == locale)
                prio = 3;
            else if (locNoMod == lang)
                prio = 2;
            else
                continue;
        }
        auto it = group->find(key);
        if (it == group->end() || it->first <= prio)
            group->insert(key, {prio, value});
    }

    auto get = [&](const char *k) { return unescapeValue(values.value(QLatin1String(k)).second); };
    auto getBool = [&](const char *k) { return values.value(QLatin1String(k)).second.trimmed() == QLatin1String("true"); };
    auto getList = [&](const char *k) { return splitList(values.value(QLatin1String(k)).second); };

    e.type = get("Type");
    e.name = get("Name");
    e.genericName = get("GenericName");
    e.comment = get("Comment");
    e.icon = get("Icon");
    e.exec = values.value(QStringLiteral("Exec")).second; // unescaped in commandLine()
    e.tryExec = get("TryExec");
    e.startupWmClass = get("StartupWMClass");
    e.dynamicIcon = get("X-Tessera-DynamicIcon");
    e.categories = getList("Categories");
    e.keywords = getList("Keywords");
    e.mimeTypes = getList("MimeType");
    e.onlyShowIn = getList("OnlyShowIn");
    e.notShowIn = getList("NotShowIn");
    e.noDisplay = getBool("NoDisplay");
    e.hidden = getBool("Hidden");
    e.terminal = getBool("Terminal");
    e.tesseraApp = getBool("X-Tessera-App");
    e.suspendable = getBool("X-Tessera-Suspend");
    e.tesseraModule = values.value(QStringLiteral("X-Tessera-Module")).second.trimmed();
    e.prewarm = getBool("X-Tessera-Prewarm");
    e.appImage = values.value(QStringLiteral("X-Tessera-AppImage")).second.trimmed();
    e.valid = !e.name.isEmpty() && (e.type.isEmpty() || e.type == QLatin1String("Application"));
    for (const QString &actionId : getList("Actions")) {
        const auto ag = actionValues.constFind(actionId.trimmed());
        if (ag == actionValues.cend())
            continue;
        Action a;
        a.id = actionId.trimmed();
        a.name = unescapeValue(ag->value(QStringLiteral("Name")).second);
        a.icon = unescapeValue(ag->value(QStringLiteral("Icon")).second);
        a.exec = ag->value(QStringLiteral("Exec")).second;
        if (!a.name.isEmpty())
            e.actions << a;
    }
    return e;
}

bool DesktopEntry::shouldShow(const QStringList &desktops) const
{
    if (!valid || noDisplay || hidden || type != QLatin1String("Application") || exec.isEmpty())
        return false;
    if (!onlyShowIn.isEmpty()) {
        bool any = false;
        for (const QString &d : desktops)
            any = any || onlyShowIn.contains(d, Qt::CaseInsensitive);
        if (!any)
            return false;
    }
    for (const QString &d : desktops)
        if (notShowIn.contains(d, Qt::CaseInsensitive))
            return false;
    if (!tryExec.isEmpty()) {
        if (QFileInfo(tryExec).isAbsolute() ? !QFileInfo(tryExec).isExecutable()
                                            : QStandardPaths::findExecutable(tryExec).isEmpty())
            return false;
    }
    return true;
}

QStringList DesktopEntry::actionCommandLine(const QString &actionId, const QStringList &uris) const
{
    for (const Action &a : actions) {
        if (a.id != actionId)
            continue;
        if (a.exec.isEmpty())
            return {};
        DesktopEntry tmp;
        tmp.exec = a.exec;
        return tmp.commandLine(uris);
    }
    return {};
}

QStringList DesktopEntry::commandLine(const QStringList &uris) const
{
    // First the general string unescape (\\s etc.), then quoting rules of the Exec key.
    const QString s = unescapeValue(exec);
    QStringList args;
    QString cur;
    bool inQuote = false, have = false;
    for (int i = 0; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (inQuote) {
            if (c == QLatin1Char('\\') && i + 1 < s.size()) {
                cur += s.at(++i);
            } else if (c == QLatin1Char('"')) {
                inQuote = false;
            } else {
                cur += c;
            }
        } else if (c == QLatin1Char('"')) {
            inQuote = true;
            have = true;
        } else if (c.isSpace()) {
            if (have || !cur.isEmpty())
                args << cur;
            cur.clear();
            have = false;
        } else {
            cur += c;
        }
    }
    if (have || !cur.isEmpty())
        args << cur;

    QStringList out;
    for (QString a : std::as_const(args)) {
        if (a.size() == 2 && a.at(0) == QLatin1Char('%')) {
            const QChar code = a.at(1);
            if (!uris.isEmpty() && (code == QLatin1Char('u') || code == QLatin1Char('f')))
                out << uris.first();
            else if (!uris.isEmpty() && (code == QLatin1Char('U') || code == QLatin1Char('F')))
                out << uris;
            continue; // %i %c %k ... are dropped
        }
        a.replace(QLatin1String("%%"), QLatin1String("%"));
        out << a;
    }
    return out;
}
