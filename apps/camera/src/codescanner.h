// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QImage>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QThreadPool>
#include <QTimer>
#include <QVideoFrame>
#include <QVideoSink>
#include <QtQml/qqmlregistration.h>

// Looks for eSIM activation codes ("LPA:1$...", the QR code a carrier hands out) in the preview and hands
// one to Settings > Add eSIM when the user taps the offer. Other QR codes are ignored.
//
// It listens to the preview's video sink: at most one frame every `interval` ms is copied by reference and
// decoded on a worker thread (the luma plane directly where the format has one). Nothing is stored or
// logged: an activation code is as good as the phone number it carries. Built without zxing-cpp
// `supported` is false and nothing is scanned.
class CodeScanner : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool supported READ supported CONSTANT)
    Q_PROPERTY(QVideoSink *videoSink READ videoSink WRITE setVideoSink NOTIFY videoSinkChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(int interval MEMBER m_interval)
    // The eSIM code in the picture; "" again `holdMs` after it was last seen.
    Q_PROPERTY(QString esimCode READ esimCode NOTIFY esimCodeChanged)
    Q_PROPERTY(int holdMs MEMBER m_holdMs)

public:
    explicit CodeScanner(QObject *parent = nullptr);
    ~CodeScanner() override;

    static bool supported();
    QVideoSink *videoSink() const { return m_sink; }
    void setVideoSink(QVideoSink *sink);
    bool active() const { return m_active; }
    void setActive(bool on);
    QString esimCode() const { return m_code; }

    // The text of the QR code in the picture, "" when there is none.
    static QString decode(const QImage &image);
    static QString decode(const QVideoFrame &frame);
    // LPA:1$<server>$<matching id>[$...]
    static bool isEsimCode(const QString &text);

    // A code was read (the worker's result; tests call it directly).
    Q_INVOKABLE void report(const QString &text);
    // Opens Settings with the code through the shell's launcher; false when nothing could be started.
    Q_INVOKABLE bool openEsim();

Q_SIGNALS:
    void videoSinkChanged();
    void activeChanged();
    void esimCodeChanged();
    void opened(const QString &code);
    void openFailed();

private:
    void onFrame(const QVideoFrame &frame);
    void clear();

    QPointer<QVideoSink> m_sink;
    QMetaObject::Connection m_frames;
    bool m_active = false;
    bool m_working = false;
    int m_interval = 350;
    int m_holdMs = 4000;
    QElapsedTimer m_last;
    QString m_code;
    QTimer m_hold;
    QThreadPool m_pool;
};
