// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// Tiny bridge for UI state that pages share without being handed an "app object": how much
// of the bottom edge the tab bar and mini player cover (lists pad themselves with it) and
// navigation requests that come from the now-playing sheet.
class MusicChrome : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Chrome)
    QML_SINGLETON

    Q_PROPERTY(qreal bottomInset READ bottomInset WRITE setBottomInset NOTIFY bottomInsetChanged)

public:
    explicit MusicChrome(QObject *parent = nullptr) : QObject(parent) {}
    qreal bottomInset() const { return m_inset; }
    void setBottomInset(qreal v)
    {
        if (!qFuzzyCompare(m_inset + 1, v + 1)) {
            m_inset = v;
            Q_EMIT bottomInsetChanged();
        }
    }

    Q_INVOKABLE void openNowPlaying() { Q_EMIT nowPlayingRequested(); }
    Q_INVOKABLE void showAlbum(const QString &id) { Q_EMIT albumRequested(id); }
    Q_INVOKABLE void showArtist(const QString &id) { Q_EMIT artistRequested(id); }

Q_SIGNALS:
    void bottomInsetChanged();
    void nowPlayingRequested();
    void albumRequested(const QString &id);
    void artistRequested(const QString &id);

private:
    qreal m_inset = 70;
};
