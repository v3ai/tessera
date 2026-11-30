// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-qmltest — QuickTest runner for module tests (tests/tst_*.qml).
// Defaults to the offscreen platform + mock services so it runs with no display.
//   tessera-qmltest -input modules/foo/tests/tst_foo.qml -import build/qml
#include <QtQuickTest>
#include <QQmlEngine>
#include <QDir>
#include <QCoreApplication>

#include "hardwarekeys.h"

class Setup : public QObject
{
    Q_OBJECT
public Q_SLOTS:
    void applicationAvailable()
    {
        HardwareKeys::instance()->install();
    }
    void qmlEngineAvailable(QQmlEngine *engine)
    {
        const QString dir = qEnvironmentVariable("TESSERA_QML_DIR", QStringLiteral(TESSERA_BUILD_QML_DIR));
        engine->addImportPath(dir);
    }
};

int main(int argc, char **argv)
{
    auto setDefault = [](const char *k, const char *v) {
        if (qEnvironmentVariableIsEmpty(k))
            qputenv(k, v);
    };
    setDefault("QT_QPA_PLATFORM", "offscreen");
    setDefault("TESSERA_MOCK", "1");
    setDefault("TESSERA_EPHEMERAL", "1");
    setDefault("QT_IM_MODULE", "qtvirtualkeyboard");
    setDefault("QT_QUICK_CONTROLS_STYLE", "Basic");
    Setup setup;
    return quick_test_main_with_setup(argc, argv, "tessera", nullptr, &setup);
}

#include "main.moc"
