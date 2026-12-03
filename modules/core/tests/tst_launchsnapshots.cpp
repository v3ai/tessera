// SPDX-License-Identifier: GPL-3.0-or-later
// LaunchSnapshots: one private picture per app and appearance, found again by source().
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QSignalSpy>
#include <QTest>

#include "launchsnapshots.h"

class TestLaunchSnapshots : public QObject
{
    Q_OBJECT

    static QImage picture(Qt::GlobalColor c)
    {
        QImage img(54, 117, QImage::Format_ARGB32_Premultiplied);
        img.fill(c);
        return img;
    }

private Q_SLOTS:
    void init()
    {
        LaunchSnapshots::instance()->setEnabled(true);
        LaunchSnapshots::instance()->clear();
    }

    void storesPerAppAndAppearance()
    {
        LaunchSnapshots *s = LaunchSnapshots::instance();
        const QString notes = QStringLiteral("org.tessera.Notes");
        QVERIFY(!s->has(notes, false));
        QVERIFY(s->source(notes, false).isEmpty());
        QSignalSpy stored(s, &LaunchSnapshots::stored);
        const int before = s->revision();
        s->store(notes, false, picture(Qt::red));
        QVERIFY(stored.wait(10000));
        QVERIFY(s->revision() > before);
        QVERIFY(s->has(notes, false));
        QVERIFY(!s->has(notes, true));
        QVERIFY(!s->has(QStringLiteral("org.tessera.Clock"), false));
        const QUrl url = s->source(notes, false);
        QVERIFY(url.isLocalFile());
        const QImage read(url.toLocalFile());
        QCOMPARE(read.size(), QSize(54, 117));
        QVERIFY(qRed(read.pixel(10, 10)) > 200 && qBlue(read.pixel(10, 10)) < 60);
        // Private to the user, inside the snapshot directory.
        const QFileInfo info(url.toLocalFile());
        QCOMPARE(info.absolutePath(), QDir(s->directory()).absolutePath());
        QVERIFY(!(info.permissions() & (QFile::ReadGroup | QFile::ReadOther | QFile::WriteGroup | QFile::WriteOther)));

        // A new picture of the same app is a new source (an Image would keep the old one).
        s->store(notes, false, picture(Qt::blue));
        QVERIFY(stored.wait(10000));
        QVERIFY(s->source(notes, false) != url);
        QCOMPARE(s->source(notes, false).toLocalFile(), url.toLocalFile());

        s->store(notes, true, picture(Qt::black));
        QVERIFY(stored.wait(10000));
        QVERIFY(s->has(notes, true));
        s->remove(notes);
        QVERIFY(!s->has(notes, false));
        QVERIFY(!s->has(notes, true));
        QVERIFY(!QFileInfo::exists(url.toLocalFile()));
    }

    void appIdsCannotLeaveTheDirectory()
    {
        LaunchSnapshots *s = LaunchSnapshots::instance();
        QSignalSpy stored(s, &LaunchSnapshots::stored);
        const QString evil = QStringLiteral("../../evil/app");
        s->store(evil, false, picture(Qt::green));
        QVERIFY(stored.wait(10000));
        const QFileInfo info(s->source(evil, false).toLocalFile());
        QCOMPARE(info.absolutePath(), QDir(s->directory()).absolutePath());
        QVERIFY(!info.fileName().contains(QLatin1Char('/')));
    }

    void disabledStoresAndShowsNothing()
    {
        LaunchSnapshots *s = LaunchSnapshots::instance();
        QSignalSpy stored(s, &LaunchSnapshots::stored);
        s->store(QStringLiteral("a"), false, picture(Qt::red));
        QVERIFY(stored.wait(10000));
        s->setEnabled(false);
        QVERIFY(!s->has(QStringLiteral("a"), false));
        QVERIFY(s->source(QStringLiteral("a"), false).isEmpty());
        s->store(QStringLiteral("b"), false, picture(Qt::red));
        QVERIFY(!s->capture(nullptr, QStringLiteral("b"), false));
        s->setEnabled(true);
        QVERIFY(s->has(QStringLiteral("a"), false));
        QVERIFY(!s->has(QStringLiteral("b"), false));
    }
};

QTEST_MAIN(TestLaunchSnapshots)
#include "tst_launchsnapshots.moc"
