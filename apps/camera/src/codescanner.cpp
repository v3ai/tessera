// SPDX-License-Identifier: GPL-3.0-or-later
#include "codescanner.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QProcess>
#include <QRegularExpression>
#include <QVideoFrameFormat>

#ifdef CAMERA_HAVE_ZXING
#include <ZXing/ReadBarcode.h>
#endif

#include <algorithm>
#include <exception>

namespace {

// A QR code held up to the camera fills enough of the picture to be read at this size; more only costs time.
constexpr int kMaxSide = 1280;

// Decodes a plane of 8-bit luma values, reading every n-th pixel of a large one.
QString decodeLuma(const uchar *data, int width, int height, int rowStride)
{
#ifdef CAMERA_HAVE_ZXING
    if (!data || width < 21 || height < 21)
        return {};
    const int n = std::max(1, (std::max(width, height) + kMaxSide - 1) / kMaxSide);
    const ZXing::ImageView view(data, width / n, height / n, ZXing::ImageFormat::Lum, rowStride * n, n);
    ZXing::ReaderOptions options;
    options.setFormats(ZXing::BarcodeFormat::QRCode);
    try {
        const auto code = ZXing::ReadBarcode(view, options);
        return code.isValid() ? QString::fromStdString(code.text()) : QString();
    } catch (const std::exception &) {
        return {};
    }
#else
    Q_UNUSED(data)
    Q_UNUSED(width)
    Q_UNUSED(height)
    Q_UNUSED(rowStride)
    return {};
#endif
}

bool mockMode()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

} // namespace

CodeScanner::CodeScanner(QObject *parent)
    : QObject(parent)
{
    m_pool.setMaxThreadCount(1);
    m_hold.setSingleShot(true);
    connect(&m_hold, &QTimer::timeout, this, &CodeScanner::clear);
}

CodeScanner::~CodeScanner()
{
    m_pool.waitForDone();          // the worker posts to this object
}

bool CodeScanner::supported()
{
#ifdef CAMERA_HAVE_ZXING
    return true;
#else
    return false;
#endif
}

void CodeScanner::setVideoSink(QVideoSink *sink)
{
    if (m_sink == sink)
        return;
    disconnect(m_frames);
    m_sink = sink;
    if (sink && supported())
        m_frames = connect(sink, &QVideoSink::videoFrameChanged, this, &CodeScanner::onFrame);
    Q_EMIT videoSinkChanged();
}

void CodeScanner::setActive(bool on)
{
    if (m_active == on)
        return;
    m_active = on;
    if (!on)
        clear();
    Q_EMIT activeChanged();
}

void CodeScanner::clear()
{
    m_hold.stop();
    if (m_code.isEmpty())
        return;
    m_code.clear();
    Q_EMIT esimCodeChanged();
}

void CodeScanner::onFrame(const QVideoFrame &frame)
{
    if (!m_active || m_working || !frame.isValid() || (m_last.isValid() && m_last.elapsed() < m_interval))
        return;
    m_last.start();
    m_working = true;
    m_pool.start([this, frame] {
        const QString text = decode(frame);
        QMetaObject::invokeMethod(this, [this, text] {
            m_working = false;
            if (!text.isEmpty())
                report(text);
        }, Qt::QueuedConnection);
    });
}

QString CodeScanner::decode(const QImage &image)
{
    if (image.isNull())
        return {};
    const QImage grey = image.convertToFormat(QImage::Format_Grayscale8);
    return decodeLuma(grey.constBits(), grey.width(), grey.height(), int(grey.bytesPerLine()));
}

QString CodeScanner::decode(const QVideoFrame &source)
{
    QVideoFrame frame = source;
    switch (frame.pixelFormat()) {
    case QVideoFrameFormat::Format_NV12:
    case QVideoFrameFormat::Format_NV21:
    case QVideoFrameFormat::Format_YUV420P:
    case QVideoFrameFormat::Format_YV12:
    case QVideoFrameFormat::Format_YUV422P:
    case QVideoFrameFormat::Format_Y8: {
        if (!frame.map(QVideoFrame::ReadOnly))
            return {};
        const QString text = decodeLuma(frame.bits(0), frame.width(), frame.height(), frame.bytesPerLine(0));
        frame.unmap();
        return text;
    }
    default:
        break;
    }
    const QImage::Format direct = QVideoFrameFormat::imageFormatFromPixelFormat(frame.pixelFormat());
    if (direct != QImage::Format_Invalid && frame.map(QVideoFrame::ReadOnly)) {
        const QString text = decode(QImage(frame.bits(0), frame.width(), frame.height(), frame.bytesPerLine(0), direct));
        frame.unmap();
        return text;
    }
    return decode(frame.toImage());
}

bool CodeScanner::isEsimCode(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("^LPA:1\\$[A-Za-z0-9.:-]+\\$[A-Za-z0-9-]*(\\$[0-9.]*)?(\\$1?)?$"),
                                       QRegularExpression::CaseInsensitiveOption);
    return text.size() <= 1024 && re.match(text).hasMatch();
}

void CodeScanner::report(const QString &text)
{
    const QString code = text.trimmed();
    if (!m_active || !isEsimCode(code))
        return;
    m_hold.start(m_holdMs);
    if (m_code == code)
        return;
    m_code = code;
    Q_EMIT esimCodeChanged();
}

bool CodeScanner::openEsim()
{
    if (m_code.isEmpty())
        return false;
    const QString code = m_code;
    bool ok = true;
    if (!mockMode()) {
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.Shell"), QStringLiteral("/org/tessera/Launcher"),
                                                        QStringLiteral("org.tessera.Launcher"), QStringLiteral("OpenUri"));
        m << code;
        const QDBusMessage r = QDBusConnection::sessionBus().call(m, QDBus::Block, 3000);
        ok = r.type() == QDBusMessage::ReplyMessage && !r.arguments().value(0).toString().isEmpty();
        if (!ok)                   // not under the Vera shell
            ok = QProcess::startDetached(QStringLiteral("tessera-app-settings"), {code});
    }
    if (ok)
        Q_EMIT opened(code);
    else
        Q_EMIT openFailed();
    return ok;
}
