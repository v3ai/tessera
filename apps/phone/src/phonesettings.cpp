#include "phonesettings.h"

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

PhoneSettings::PhoneSettings(QObject *parent)
    : QObject(parent)
{
    if (!qEnvironmentVariableIsSet("TESSERA_MOCK"))
        setDirectory(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation));
}

void PhoneSettings::setDirectory(const QString &dir)
{
    if (dir == m_dir)
        return;
    m_dir = dir;
    load();
    emit directoryChanged();
}

static QVariantMap readJson(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
}

void PhoneSettings::load()
{
    if (m_dir.isEmpty())
        return;
    const QVariantMap ui = readJson(m_dir + "/ui.json");
    const int tab = ui.contains("lastTab") ? ui.value("lastTab").toInt() : -1;
    if (tab != m_lastTab) {
        m_lastTab = tab;
        emit lastTabChanged();
    }
    const QString vm = readJson(m_dir + "/voicemail.json").value("number").toString();
    if (vm != m_voicemail) {
        m_voicemail = vm;
        emit voicemailNumberChanged();
    }
}

void PhoneSettings::write(const QString &file, const QVariantMap &values) const
{
    if (m_dir.isEmpty())
        return;
    QDir().mkpath(m_dir);
    QSaveFile f(m_dir + "/" + file);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject::fromVariantMap(values)).toJson(QJsonDocument::Compact));
    f.commit();
}

void PhoneSettings::setLastTab(int tab)
{
    if (tab == m_lastTab)
        return;
    m_lastTab = tab;
    write("ui.json", { { "lastTab", tab } });
    emit lastTabChanged();
}

void PhoneSettings::setVoicemailNumber(const QString &number)
{
    const QString n = number.trimmed();
    if (n == m_voicemail)
        return;
    m_voicemail = n;
    write("voicemail.json", { { "number", n } });
    emit voicemailNumberChanged();
}
