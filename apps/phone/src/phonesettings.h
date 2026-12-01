#pragma once
#include <QObject>
#include <QtQml/qqmlregistration.h>

// Small persisted app state, JSON files below the app data dir:
//   ui.json         {"lastTab": 3}            the tab shown at the next start
//   voicemail.json  {"number": "+1 555 0000"}  the carrier's voicemail number
// In mock mode (TESSERA_MOCK) nothing is read or written unless `directory` is set.
class PhoneSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString directory READ directory WRITE setDirectory NOTIFY directoryChanged)
    // -1 until a tab was remembered.
    Q_PROPERTY(int lastTab READ lastTab WRITE setLastTab NOTIFY lastTabChanged)
    Q_PROPERTY(QString voicemailNumber READ voicemailNumber WRITE setVoicemailNumber NOTIFY voicemailNumberChanged)
public:
    explicit PhoneSettings(QObject *parent = nullptr);

    QString directory() const { return m_dir; }
    void setDirectory(const QString &dir);
    int lastTab() const { return m_lastTab; }
    void setLastTab(int tab);
    QString voicemailNumber() const { return m_voicemail; }
    void setVoicemailNumber(const QString &number);

signals:
    void directoryChanged();
    void lastTabChanged();
    void voicemailNumberChanged();

private:
    void load();
    void write(const QString &file, const QVariantMap &values) const;
    QString m_dir;
    int m_lastTab = -1;
    QString m_voicemail;
};
