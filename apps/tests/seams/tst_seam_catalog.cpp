// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: the apps' .desktop files -> the shell's App Library and the home screen's default dock.
//
// Real install, no mock: the .desktop files this build generates (the same text the packages
// install) are read by the shell's AppModel; their Categories go through the App Library's
// category mapping (modules/applibrary/qml/Library.js) and their names / categories / keywords
// through the home screen's first-run layout (modules/homescreen/qml/HomeLayout.js). Both
// scripts are pure JavaScript and run here as shipped.
#include <QFile>
#include <QJSEngine>
#include <QtTest>

#include "appmodel.h"

namespace {
QJSValue loadScript(QJSEngine &js, const QString &relPath)
{
    QFile f(QStringLiteral(TESSERA_SOURCE_DIR "/") + relPath);
    if (!f.open(QIODevice::ReadOnly))
        return js.newErrorObject(QJSValue::GenericError, QStringLiteral("cannot read ") + relPath);
    QString src = QString::fromUtf8(f.readAll());
    src.remove(QStringLiteral(".pragma library"));
    return js.evaluate(src, relPath);
}
} // namespace

class TstSeamCatalog : public QObject
{
    Q_OBJECT
    QJSEngine m_lib, m_home;
    QVariantList m_apps;   // what HomeLayoutModel.installed() builds from AppModel

    QVariantMap app(const QString &id) const
    {
        for (const QVariant &v : m_apps)
            if (v.toMap().value("appId").toString() == id)
                return v.toMap();
        return {};
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(!loadScript(m_lib, QStringLiteral("modules/applibrary/qml/Library.js")).isError());
        QVERIFY(!loadScript(m_home, QStringLiteral("modules/homescreen/qml/HomeLayout.js")).isError());

        AppModel *model = AppModel::instance();
        model->setApplicationDirs({QStringLiteral(TESSERA_APPS_DESKTOP_DIR)});
        QVERIFY(!model->mock());
        QVERIFY(model->count() >= 14);
        for (int i = 0; i < model->count(); ++i) {
            const QVariantMap a = model->get(i);
            m_apps << QVariantMap{{"appId", a.value("appId")}, {"name", a.value("name")}, {"genericName", a.value("genericName")},
                                  {"categories", a.value("categories")}, {"keywords", a.value("keywords")}};
        }
    }

    void everyAppLandsInTheRightLibraryCategory_data()
    {
        QTest::addColumn<QString>("appId");
        QTest::addColumn<QString>("category");
        // Communication
        QTest::newRow("phone") << "org.tessera.Phone" << "social";
        QTest::newRow("messages") << "org.tessera.Messages" << "social";
        QTest::newRow("contacts") << "org.tessera.Contacts" << "social";
        // Productivity
        QTest::newRow("calendar") << "org.tessera.Calendar" << "productivity";
        QTest::newRow("notes") << "org.tessera.Notes" << "productivity";
        QTest::newRow("reminders") << "org.tessera.Reminders" << "productivity";
        // Utilities
        QTest::newRow("calculator") << "org.tessera.Calculator" << "utilities";
        QTest::newRow("clock") << "org.tessera.Clock" << "utilities";
        QTest::newRow("files") << "org.tessera.Files" << "utilities";
        QTest::newRow("settings") << "org.tessera.Settings" << "utilities";
        // Entertainment, creativity, information
        QTest::newRow("music") << "org.tessera.Music" << "entertainment";
        QTest::newRow("camera") << "org.tessera.Camera" << "creativity";
        QTest::newRow("photos") << "org.tessera.Photos" << "creativity";
        QTest::newRow("browser") << "org.tessera.Browser" << "information";
        QTest::newRow("weather") << "org.tessera.Weather" << "information";
    }
    void everyAppLandsInTheRightLibraryCategory()
    {
        QFETCH(QString, appId);
        QFETCH(QString, category);
        const QVariantMap a = app(appId);
        QVERIFY2(!a.isEmpty(), "not listed by AppModel");
        const QJSValue fn = m_lib.globalObject().property("categoryOf");
        QVERIFY(fn.isCallable());
        const QString got = fn.call({m_lib.toScriptValue(a.value("categories"))}).toString();
        QVERIFY2(got == category, qPrintable(QStringLiteral("%1: Categories=%2 -> '%3', want '%4'")
                                                 .arg(appId, a.value("categories").toStringList().join(';'), got, category)));
    }

    void noAppFallsIntoOther()
    {
        const QJSValue fn = m_lib.globalObject().property("categoryOf");
        for (const QVariant &v : m_apps) {
            const QVariantMap a = v.toMap();
            const QString id = a.value("appId").toString();
            if (id.endsWith(QLatin1String("Template")) || id.endsWith(QLatin1String("KitGallery")))
                continue;   // developer apps
            QVERIFY2(fn.call({m_lib.toScriptValue(a.value("categories"))}).toString() != QLatin1String("other"), qPrintable(id));
        }
    }

    void firstRunDockIsPhoneMessagesBrowserCamera()
    {
        const QJSValue fn = m_home.globalObject().property("defaultLayout");
        QVERIFY(fn.isCallable());
        const QJSValue layout = fn.call({m_home.toScriptValue(m_apps)});
        QVERIFY2(!layout.isError(), qPrintable(layout.toString()));
        const QVariantList dock = layout.property("dock").toVariant().toList();
        QStringList ids;
        for (const QVariant &d : dock)
            ids << d.toMap().value("appId").toString();
        QCOMPARE(ids, (QStringList{"org.tessera.Phone", "org.tessera.Messages", "org.tessera.Browser", "org.tessera.Camera"}));
        // And they are not repeated on the first page.
        const QVariantList page = layout.property("pages").property(0).toVariant().toList();
        for (const QVariant &it : page)
            QVERIFY2(!ids.contains(it.toMap().value("appId").toString()), qPrintable(it.toMap().value("appId").toString()));
    }

    void dockPickIsIndependentOfInstallOrder()
    {
        // The model lists apps alphabetically today; the dock must not depend on that.
        const QJSValue fn = m_home.globalObject().property("defaultLayout");
        QVariantList reversed;
        for (int i = int(m_apps.size()) - 1; i >= 0; --i)
            reversed << m_apps.at(i);
        const QVariantList dock = fn.call({m_home.toScriptValue(reversed)}).property("dock").toVariant().toList();
        QStringList ids;
        for (const QVariant &d : dock)
            ids << d.toMap().value("appId").toString();
        QCOMPARE(ids, (QStringList{"org.tessera.Phone", "org.tessera.Messages", "org.tessera.Browser", "org.tessera.Camera"}));
    }
};

QTEST_MAIN(TstSeamCatalog)
#include "tst_seam_catalog.moc"
