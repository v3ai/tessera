// SPDX-License-Identifier: GPL-3.0-or-later
//
// tessera-qml-overrides: fails when a QML type redeclares a member of its base type.
//
//   tessera-qml-overrides [--import DIR]... [--allow FILE] [--skip TYPE]... [--verbose] URI...
//
// A QML `property bool enabled` on an Item shadows Item.enabled: callers' `enabled: false` then sets
// the new property while the item keeps taking input, and Qt 6.11+ logs "Member enabled of the
// object X overrides a member of the base object" (seen on the device for KitButton, NavButton,
// Toggle, Slider, ...). Newer Qt also resolves such names differently in compiled bindings, so
// the redeclaration breaks code that worked on older Qt.
//
// For every type listed in the module's qmldir (in the import paths) the tool compiles and creates
// one instance and walks the object tree it built. At every QML-defined level of a metaobject it
// reports a property or method whose name the base class already has, and at C++ levels a
// property the C++ base already declares (QQuickPinchArea.enabled). It also collects Qt's own
// "overrides a member" log lines (Qt 6.11+), so the check is the same on old and new Qt.
// All other log output of the probe instances (missing required properties, a page without its
// stack, ...) is expected and only shown with --verbose.
//
// --allow FILE: known findings, one "<URI> <Class>.<member>" per line (# comments), reported but
// not failed; entries that no longer match are listed so they can be removed.
// Exit status: 0 clean, 1 findings or types that did not compile, 2 usage.
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QMetaMethod>
#include <QMetaObject>
#include <QMetaProperty>
#include <QPointer>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QRegularExpression>
#include <QSet>
#include <QTextStream>
#include <QUrl>

#include <cstdio>

namespace {

struct Finding {
    QString key;        // "<URI> <Class>.<member>"
    QString detail;
    QString foundIn;    // first type whose instance showed it
};

QStringList g_log;
QList<QPair<QString, QString>> g_qtOverrides;   // (class, member) from Qt's own warning
bool g_verbose = false;

void handler(QtMsgType, const QMessageLogContext &, const QString &msg)
{
    static const QRegularExpression re(QStringLiteral("Member (\\w+) of the object (\\w+) overrides a member of the base object"));
    const auto m = re.match(msg);
    if (m.hasMatch())
        g_qtOverrides.append({m.captured(2), m.captured(1)});
    g_log.append(msg);
}

// KitButton_QMLTYPE_15 -> KitButton, Foo_QML_3 -> Foo
QString baseName(const char *className)
{
    QString n = QString::fromLatin1(className);
    static const QRegularExpression re(QStringLiteral("_QML(TYPE)?_\\d+$"));
    while (re.match(n).hasMatch())
        n.remove(re);
    return n;
}

// An object declared with extra members inside some file (`MouseArea { function update() {} }`):
// Foo_QML_12, as opposed to the root of a type's own file (Foo_QMLTYPE_3).
bool isInlineLevel(const QMetaObject *mo)
{
    static const QRegularExpression re(QStringLiteral("_QML_\\d+$"));
    return re.match(QString::fromLatin1(mo->className())).hasMatch();
}

bool isQmlLevel(const QMetaObject *mo)
{
    const QByteArray c = mo->className();
    return c.contains("_QMLTYPE_") || c.contains("_QML_");
}

// Class (in `sup`'s chain) that declares property `name`.
QString declaringClassOfProperty(const QMetaObject *sup, const char *name)
{
    for (const QMetaObject *m = sup; m; m = m->superClass()) {
        const int i = m->indexOfProperty(name);
        if (i >= 0 && i >= m->propertyOffset())
            return baseName(m->className());
    }
    return baseName(sup->className());
}

QString declaringClassOfMethod(const QMetaObject *sup, const QByteArray &name)
{
    for (const QMetaObject *m = sup; m; m = m->superClass()) {
        for (int i = m->methodOffset(); i < m->methodCount(); ++i) {
            if (m->method(i).name() == name)
                return baseName(m->className());
        }
    }
    return baseName(sup->className());
}

// Qt C++ members that Qt 6.12 reports as "overrides a member of the base object" (device logs).
bool qtWarns(const QString &cls, const char *member)
{
    static const QSet<QString> known = {QStringLiteral("QQuickPinchArea.enabled")};
    return known.contains(cls + QLatin1Char('.') + QString::fromLatin1(member));
}

bool superHasMethod(const QMetaObject *sup, const QByteArray &name)
{
    for (int i = 0; i < sup->methodCount(); ++i) {
        if (sup->method(i).name() == name)
            return true;
    }
    return false;
}

class Scanner
{
public:
    QString uri;
    QString type;
    QHash<QString, Finding> *findings = nullptr;
    // Types of the modules this one depends on (Tessera.Kit for apps): their own check reports them.
    const QSet<QString> *foreign = nullptr;
    QString qrcPath;    // "/qt/qml/TesseraApp/Phone/": files of this module

    void add(const QString &cls, const QString &member, const QString &detail)
    {
        if (foreign && foreign->contains(cls))
            return;
        const QString key = uri + QLatin1Char(' ') + cls + QLatin1Char('.') + member;
        if (!findings->contains(key))
            findings->insert(key, Finding{key, detail, type});
    }

    void scanObject(QObject *o)
    {
        for (const QMetaObject *mo = o->metaObject(); mo && mo->superClass(); mo = mo->superClass()) {
            if (m_levels.contains(mo))
                continue;
            m_levels.insert(mo);
            const QMetaObject *sup = mo->superClass();
            QString cls = baseName(mo->className());
            const bool qml = isQmlLevel(mo);
            if (isInlineLevel(mo)) {
                // Declared in the file the object was created from: count it only for that module.
                const QQmlContext *ctx = qmlContext(o);
                const QString url = ctx ? ctx->baseUrl().toString() : QString();
                if (!url.contains(qrcPath) && !url.contains(QLatin1String("/tessera-qml-overrides/")))
                    continue;
                cls = QFileInfo(QUrl(url).path()).completeBaseName() + QLatin1Char('/') + cls;
            }
            for (int i = mo->propertyOffset(); i < mo->propertyCount(); ++i) {
                const char *name = mo->property(i).name();
                // C++ levels: Qt's own types redeclare members on purpose (MouseArea.enabled,
                // NumberAnimation.from, ...) and mark them as overrides in newer Qt. Only the ones
                // Qt 6.12 still warns about count (seen on the device).
                if (!qml && !qtWarns(cls, name))
                    continue;
                if (sup->indexOfProperty(name) >= 0) {
                    add(cls, QString::fromLatin1(name),
                        QStringLiteral("property '%1' redeclares %2.%1").arg(QString::fromLatin1(name),
                                                                           declaringClassOfProperty(sup, name)));
                }
            }
            if (!qml)
                continue;
            // QML functions and signals that reuse a base method name (function forceActiveFocus(),
            // signal clicked on a MouseArea root). Change signals of redeclared properties are
            // already reported through the property.
            for (int i = mo->methodOffset(); i < mo->methodCount(); ++i) {
                const QMetaMethod m = mo->method(i);
                const QByteArray name = m.name();
                if (name.endsWith("Changed") && mo->indexOfProperty(name.left(name.size() - 7).constData()) >= mo->propertyOffset())
                    continue;
                if (superHasMethod(sup, name)) {
                    add(cls, QString::fromLatin1(name),
                        QStringLiteral("%1 '%2' redeclares %3.%2()")
                            .arg(m.methodType() == QMetaMethod::Signal ? QStringLiteral("signal") : QStringLiteral("function"),
                                 QString::fromLatin1(name), declaringClassOfMethod(sup, name)));
                }
            }
        }
    }

    void walk(QObject *o, int depth = 0)
    {
        if (!o || depth > 200 || m_seen.contains(o))
            return;
        m_seen.insert(o);
        scanObject(o);
        const auto kids = o->children();
        for (QObject *c : kids)
            walk(c, depth + 1);
        if (auto *item = qobject_cast<QQuickItem *>(o)) {
            const auto items = item->childItems();
            for (QQuickItem *c : items)
                walk(c, depth + 1);
        }
    }

private:
    QSet<QObject *> m_seen;
    QSet<const QMetaObject *> m_levels;
};

struct QmldirType {
    QString name;
    bool singleton = false;
};

struct Qmldir {
    QList<QmldirType> types;
    QStringList depends;
};

Qmldir readQmldir(const QString &path)
{
    Qmldir out;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    QTextStream ts(&f);
    while (!ts.atEnd()) {
        const QStringList t = ts.readLine().split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (t.isEmpty())
            continue;
        if (t[0] == QLatin1String("singleton") && t.size() >= 4 && t[3].endsWith(QLatin1String(".qml")))
            out.types.append({t[1], true});
        else if (t[0] == QLatin1String("depends") && t.size() >= 2)
            out.depends << t[1];
        else if (t.size() >= 3 && t[0].at(0).isUpper() && t[2].endsWith(QLatin1String(".qml")))
            out.types.append({t[0], false});
    }
    return out;
}

QString findQmldir(const QStringList &dirs, const QString &uri)
{
    for (const QString &dir : dirs) {
        const QString p = dir + QLatin1Char('/') + QString(uri).replace(QLatin1Char('.'), QLatin1Char('/')) + QStringLiteral("/qmldir");
        if (QFile::exists(p))
            return p;
    }
    return {};
}

void print(const QString &s)
{
    std::fputs(qPrintable(s + QLatin1Char('\n')), stdout);
    std::fflush(stdout);
}

} // namespace

int main(int argc, char **argv)
{
    if (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM"))
        qputenv("QT_QPA_PLATFORM", "offscreen");
    qInstallMessageHandler(handler);
    QGuiApplication app(argc, argv);

    QStringList imports;
    QStringList uris;
    QSet<QString> skip;
    QString allowFile;
    const QStringList args = app.arguments().mid(1);
    for (int i = 0; i < args.size(); ++i) {
        const QString &a = args[i];
        if (a == QLatin1String("--import") && i + 1 < args.size())
            imports << args[++i];
        else if (a == QLatin1String("--allow") && i + 1 < args.size())
            allowFile = args[++i];
        else if (a == QLatin1String("--skip") && i + 1 < args.size())
            skip.insert(args[++i]);
        else if (a == QLatin1String("--verbose"))
            g_verbose = true;
        else if (a.startsWith(QLatin1String("--"))) {
            print(QStringLiteral("usage: tessera-qml-overrides [--import DIR]... [--allow FILE] [--skip TYPE]... [--verbose] URI..."));
            return 2;
        } else
            uris << a;
    }
    if (uris.isEmpty()) {
        print(QStringLiteral("usage: tessera-qml-overrides [--import DIR]... [--allow FILE] [--skip TYPE]... [--verbose] URI..."));
        return 2;
    }

    QQmlEngine engine;
    for (const QString &dir : std::as_const(imports))
        engine.addImportPath(dir);
    QStringList searchDirs = imports;
    searchDirs += engine.importPathList();

    QHash<QString, Finding> findings;
    QStringList errors;
    int types = 0;

    // "TesseraApp.*": every module directly below TesseraApp/ that has a qmldir.
    QStringList expanded;
    for (const QString &uri : std::as_const(uris)) {
        if (!uri.endsWith(QLatin1String(".*"))) {
            expanded << uri;
            continue;
        }
        const QString prefix = uri.left(uri.size() - 2);
        QSet<QString> found;
        for (const QString &dir : std::as_const(searchDirs)) {
            QDir d(dir + QLatin1Char('/') + QString(prefix).replace(QLatin1Char('.'), QLatin1Char('/')));
            const QStringList subs = d.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
            for (const QString &s : subs) {
                if (QFile::exists(d.filePath(s + QStringLiteral("/qmldir"))))
                    found.insert(prefix + QLatin1Char('.') + s);
            }
        }
        QStringList sorted(found.begin(), found.end());
        sorted.sort();
        expanded += sorted;
    }
    uris = expanded;

    for (const QString &uri : std::as_const(uris)) {
        const QString qmldir = findQmldir(searchDirs, uri);
        if (qmldir.isEmpty()) {
            errors << QStringLiteral("%1: no qmldir in the import paths").arg(uri);
            continue;
        }
        const Qmldir dir = readQmldir(qmldir);
        QSet<QString> foreign;
        for (const QString &dep : dir.depends) {
            const QString p = findQmldir(searchDirs, dep);
            if (p.isEmpty())
                continue;
            for (const QmldirType &t : readQmldir(p).types)
                foreign.insert(t.name);
        }
        for (const QmldirType &t : dir.types)
            foreign.remove(t.name);
        for (const QmldirType &t : dir.types) {
            if (skip.contains(t.name) || skip.contains(uri + QLatin1Char('/') + t.name))
                continue;
            ++types;
            Scanner sc;
            sc.uri = uri;
            sc.type = t.name;
            sc.findings = &findings;
            sc.foreign = &foreign;
            sc.qrcPath = QStringLiteral("/qt/qml/") + QString(uri).replace(QLatin1Char('.'), QLatin1Char('/')) + QLatin1Char('/');
            const int qtBefore = int(g_qtOverrides.size());
            const int logBefore = int(g_log.size());
            if (t.singleton) {
                QObject *s = engine.singletonInstance<QObject *>(uri, t.name);
                if (s)
                    sc.walk(s);
                else
                    errors << QStringLiteral("%1/%2: singleton not created").arg(uri, t.name);
            } else {
                QQmlComponent c(&engine);
                c.setData(QStringLiteral("import QtQuick\nimport %1\n%2 {}\n").arg(uri, t.name).toUtf8(),
                          QUrl(QStringLiteral("file:///tessera-qml-overrides/%1Probe.qml").arg(t.name)));
                if (c.isError()) {
                    errors << QStringLiteral("%1/%2: %3").arg(uri, t.name, c.errorString().trimmed());
                } else {
                    QObject *o = c.beginCreate(engine.rootContext());
                    if (o) {
                        sc.walk(o);
                        c.completeCreate();
                        delete o;
                    } else {
                        errors << QStringLiteral("%1/%2: not created: %3").arg(uri, t.name, c.errorString().trimmed());
                    }
                }
                QCoreApplication::processEvents();
            }
            for (int i = qtBefore; i < g_qtOverrides.size(); ++i)
                sc.add(baseName(g_qtOverrides[i].first.toLatin1().constData()), g_qtOverrides[i].second,
                       QStringLiteral("Qt: member '%1' overrides a member of the base object").arg(g_qtOverrides[i].second));
            if (g_verbose) {
                for (int i = logBefore; i < g_log.size(); ++i)
                    print(QStringLiteral("  [%1/%2] %3").arg(uri, t.name, g_log[i]));
            }
        }
    }

    QSet<QString> allowed;
    if (!allowFile.isEmpty()) {
        QFile f(allowFile);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            print(QStringLiteral("cannot read %1").arg(allowFile));
            return 2;
        }
        QTextStream ts(&f);
        while (!ts.atEnd()) {
            const QString l = ts.readLine().section(QLatin1Char('#'), 0, 0).simplified();
            if (!l.isEmpty())
                allowed.insert(l);
        }
    }

    QStringList keys = findings.keys();
    keys.sort();
    int bad = 0;
    for (const QString &k : std::as_const(keys)) {
        const Finding &f = findings[k];
        const bool known = allowed.contains(k);
        if (!known)
            ++bad;
        print(QStringLiteral("%1 %2: %3 (seen in %4)").arg(known ? QStringLiteral("known") : QStringLiteral("OVERRIDE"), k, f.detail, f.foundIn));
    }
    QStringList stale;
    for (const QString &a : std::as_const(allowed)) {
        const QString u = a.section(QLatin1Char(' '), 0, 0);
        if (uris.contains(u) && !findings.contains(a))
            stale << a;
    }
    stale.sort();
    for (const QString &s : std::as_const(stale))
        print(QStringLiteral("fixed (remove from the allow list): %1").arg(s));
    for (const QString &e : std::as_const(errors))
        print(QStringLiteral("ERROR %1").arg(e));

    print(QStringLiteral("%1 types checked in %2: %3 override(s), %4 known, %5 error(s)")
              .arg(types).arg(uris.join(QStringLiteral(", "))).arg(bad).arg(findings.size() - bad).arg(errors.size()));
    return (bad > 0 || !errors.isEmpty()) ? 1 : 0;
}
