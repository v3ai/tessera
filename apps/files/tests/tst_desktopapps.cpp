// DesktopApps: .desktop discovery for "Open With", MIME matching and ordering, mimeapps.list,
// Exec field codes, and launching (dry run).
#include "desktopapps.h"

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>

namespace {
void put(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY(f.open(QIODevice::WriteOnly));
    f.write(data);
}

QStringList names(const QVariantList &apps)
{
    QStringList out;
    for (const QVariant &v : apps)
        out << v.toMap().value(QStringLiteral("name")).toString();
    return out;
}
} // namespace

class TstDesktopApps : public QObject
{
    Q_OBJECT
    QTemporaryDir m_tmp;
    QString m_user, m_system, m_config, m_files;

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_user = m_tmp.filePath(QStringLiteral("user"));
        m_system = m_tmp.filePath(QStringLiteral("system"));
        m_config = m_tmp.filePath(QStringLiteral("config"));
        m_files = m_tmp.filePath(QStringLiteral("files"));
        const QString sys = m_system + QStringLiteral("/applications/");
        put(sys + "org.test.Reader.desktop",
            "[Desktop Entry]\nType=Application\nName=Reader\nName[de]=Leser\nIcon=reader\n"
            "Exec=reader --open %U\nMimeType=application/pdf;\n");
        put(sys + "org.test.Writer.desktop",
            "[Desktop Entry]\nType=Application\nName=Writer\nExec=writer %f\nMimeType=text/plain;\n");
        put(sys + "org.test.Notes.desktop",
            "[Desktop Entry]\nType=Application\nName=Notes\nExec=notes\nMimeType=text/markdown;\n");
        put(sys + "org.test.Term.desktop",
            "[Desktop Entry]\nType=Application\nName=Pager\nExec=less %f\nTerminal=true\nMimeType=text/plain;\n");
        put(sys + "org.test.Gone.desktop",
            "[Desktop Entry]\nType=Application\nName=Gone\nExec=gone %f\nTryExec=/nonexistent/gone\nMimeType=text/plain;\n");
        put(sys + "org.test.Helper.desktop",
            "[Desktop Entry]\nType=Application\nName=Helper\nNoDisplay=true\nExec=helper %f\nMimeType=application/pdf;\n");
        put(sys + "org.test.Masked.desktop",
            "[Desktop Entry]\nType=Application\nName=Masked\nExec=masked %f\nMimeType=application/pdf;\n");
        put(sys + "org.test.Link.desktop", "[Desktop Entry]\nType=Link\nName=Link\nURL=https://example.org\nMimeType=application/pdf;\n");
        put(sys + "org.tessera.Files.desktop",
            "[Desktop Entry]\nType=Application\nName=Files\nExec=files %U\nMimeType=application/pdf;inode/directory;\n");
        put(sys + "vendor/Viewer.desktop",
            "[Desktop Entry]\nType=Application\nName=Vendor Viewer\nExec=\"/opt/vendor viewer/bin\" %F\nMimeType=application/pdf;\n");
        put(sys + "org.test.Plain.desktop",
            "[Desktop Entry]\nType=Application\nName=Plain\nExec=plain\n");
        // The user directory wins: it hides Masked.
        put(m_user + "/applications/org.test.Masked.desktop", "[Desktop Entry]\nType=Application\nName=Masked\nHidden=true\n");
        // Associations: Plain handles PDFs by association; Reader is the default for PDFs.
        put(m_config + "/mimeapps.list",
            "[Default Applications]\napplication/pdf=org.test.Missing.desktop;org.test.Reader.desktop;\n"
            "[Added Associations]\napplication/pdf=org.test.Plain.desktop;\n"
            "[Removed Associations]\ntext/plain=org.test.Writer.desktop;\n");
        put(m_files + "/a.pdf", "%PDF-1.4\n");
        put(m_files + "/notes.md", "# notes\n");
        put(m_files + "/plain.txt", "hello\n");
        put(m_files + "/blob.unknownext", QByteArray(16, '\0'));
    }

    void init()
    {
        QLocale::setDefault(QLocale::c());
    }

    void appsForPdf()
    {
        DesktopApps d;
        d.setDataDirs({m_user, m_system});
        d.setConfigDirs({m_config});
        const QVariantList apps = d.appsFor(m_files + "/a.pdf");
        // Default first (the missing default is skipped), then by name; Files itself, a Type=Link,
        // the user-hidden Masked are left out; NoDisplay helpers still handle files.
        QCOMPARE(names(apps), (QStringList{QStringLiteral("Reader"), QStringLiteral("Helper"), QStringLiteral("Plain"),
                                           QStringLiteral("Vendor Viewer")}));
        QVERIFY(apps.first().toMap().value(QStringLiteral("isDefault")).toBool());
        QVERIFY(!apps.at(1).toMap().value(QStringLiteral("isDefault")).toBool());
        QCOMPARE(apps.last().toMap().value(QStringLiteral("id")).toString(), QStringLiteral("vendor-Viewer"));
        QCOMPARE(d.mimeTypeOf(m_files + "/a.pdf"), QStringLiteral("application/pdf"));
    }

    void parentTypesComeAfterExactOnes()
    {
        DesktopApps d;
        d.setDataDirs({m_user, m_system});
        d.setConfigDirs({m_config});
        // text/markdown: Notes declares it; Writer takes text/plain (its parent) but the association
        // is removed for text/plain; Pager needs a terminal; Gone's TryExec is missing.
        QCOMPARE(names(d.appsFor(m_files + "/notes.md")), QStringList{QStringLiteral("Notes")});
        QCOMPARE(names(d.appsFor(m_files + "/plain.txt")), QStringList());
        d.setConfigDirs({});
        QCOMPARE(names(d.appsFor(m_files + "/notes.md")), (QStringList{QStringLiteral("Notes"), QStringLiteral("Writer")}));
    }

    void localisedName()
    {
        QLocale::setDefault(QLocale(QLocale::German, QLocale::Germany));
        DesktopApps d;
        d.setDataDirs({m_system});
        d.setConfigDirs({});
        QVERIFY(names(d.appsFor(m_files + "/a.pdf")).contains(QStringLiteral("Leser")));
    }

    void unknownTypeHasNoApps()
    {
        DesktopApps d;
        d.setDataDirs({m_system});
        d.setConfigDirs({});
        QCOMPARE(d.appsFor(m_files + "/blob.unknownext").size(), 0);
    }

    void execFieldCodes_data()
    {
        QTest::addColumn<QString>("exec");
        QTest::addColumn<QStringList>("expected");
        const QString p = QStringLiteral("/home/u/My File.pdf");
        const QString u = QUrl::fromLocalFile(p).toString();
        QTest::newRow("%f") << "viewer %f" << QStringList{"viewer", p};
        QTest::newRow("%U") << "viewer --new %U" << QStringList{"viewer", "--new", u};
        QTest::newRow("none: appended") << "viewer" << QStringList{"viewer", p};
        QTest::newRow("quoted program") << "\"/opt/my app/run\" %F" << QStringList{"/opt/my app/run", p};
        QTest::newRow("escaped quote") << "sh -c \"echo \\\"hi\\\"\" %f" << QStringList{"sh", "-c", "echo \"hi\"", p};
        QTest::newRow("%i %c %k %%") << "app %i --title=%c --from %k 100%% %f"
                                     << QStringList{"app", "--icon", "doc-icon", "--title=Doc", "--from", "/x/doc.desktop", "100%", p};
        QTest::newRow("deprecated dropped") << "app %d %m %f" << QStringList{"app", p};
        QTest::newRow("unterminated quote") << "app \"oops %f" << QStringList();
    }
    void execFieldCodes()
    {
        QFETCH(QString, exec);
        QFETCH(QStringList, expected);
        DesktopApps::Entry e;
        e.exec = exec;
        e.name = QStringLiteral("Doc");
        e.icon = QStringLiteral("doc-icon");
        e.file = QStringLiteral("/x/doc.desktop");
        QCOMPARE(DesktopApps::expandExec(e, QStringLiteral("/home/u/My File.pdf")), expected);
    }

    void launchDryRun()
    {
        DesktopApps d;
        d.setDataDirs({m_user, m_system});
        d.setConfigDirs({m_config});
        d.setDryRun(true);
        QSignalSpy spy(&d, &DesktopApps::launched);
        QVERIFY(d.launch(QStringLiteral("org.test.Reader"), m_files + "/a.pdf"));
        QCOMPARE(spy.count(), 1);
        QCOMPARE(d.lastLaunch(), QStringLiteral("org.test.Reader|reader --open ") + QUrl::fromLocalFile(m_files + "/a.pdf").toString());
        QVERIFY(!d.launch(QStringLiteral("org.test.Nope"), m_files + "/a.pdf"));
        QCOMPARE(spy.count(), 1);
    }

    void mockModeHasFixedApps()
    {
        qputenv("TESSERA_MOCK", "1");
        DesktopApps d;
        qunsetenv("TESSERA_MOCK");
        QCOMPARE(names(d.appsFor(m_files + "/a.pdf")), (QStringList{QStringLiteral("Document Viewer"), QStringLiteral("Print")}));
        QVERIFY(d.launch(QStringLiteral("org.example.TextEditor"), m_files + "/plain.txt"));   // never started
        QCOMPARE(d.lastLaunch(), QStringLiteral("org.example.TextEditor|text-editor ") + m_files + "/plain.txt");
    }
};

QTEST_GUILESS_MAIN(TstDesktopApps)
#include "tst_desktopapps.moc"
