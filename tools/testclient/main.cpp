// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-testclient — a tiny Wayland client (shm buffers, no GL) used to prove
// that app surfaces composite inside tessera. Draws a recognisable pattern,
// counts taps and prints its window size and where each touch begins.
//   WAYLAND_DISPLAY=tessera-0 QT_QPA_PLATFORM=wayland tessera-testclient
//       [--maximized | --fullscreen] [--dialog]
// --maximized / --fullscreen  request that state (xdg set_maximized / set_fullscreen)
// --dialog                    after 500 ms open a transient child window (xdg
//                             set_parent), print "dialog size WxH", close it after 1 s
#include <QGuiApplication>
#include <QLinearGradient>
#include <QMouseEvent>
#include <QPainter>
#include <QRasterWindow>
#include <QTimer>
#include <QTouchEvent>

class TestWindow : public QRasterWindow
{
public:
    explicit TestWindow(const char *tag = "size")
        : m_tag(tag)
    {
        setTitle(QStringLiteral("Tessera Test Client"));
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        const QRect r(0, 0, width(), height());
        p.setRenderHint(QPainter::Antialiasing);
        QLinearGradient g(0, 0, 0, height());
        g.setColorAt(0, QColor(0x10, 0x9e, 0x8f));
        g.setColorAt(1, QColor(0x0b, 0x4f, 0x9c));
        p.fillRect(r, g);
        // checker strip so scaling artefacts are visible
        const int s = 24;
        for (int x = 0; x < width(); x += s)
            p.fillRect(x, 0, s / 2, s / 2, (x / s) % 2 ? Qt::white : Qt::black);
        p.setPen(Qt::white);
        QFont f = p.font();
        f.setPixelSize(26);
        f.setBold(true);
        p.setFont(f);
        p.drawText(r.adjusted(0, -60, 0, -60), Qt::AlignCenter, QStringLiteral("Wayland client"));
        f.setPixelSize(16);
        f.setBold(false);
        p.setFont(f);
        p.drawText(r.adjusted(0, 10, 0, 10), Qt::AlignCenter,
                   QStringLiteral("%1 x %2   taps: %3").arg(width()).arg(height()).arg(m_taps));
        p.setBrush(QColor(255, 255, 255, 60));
        p.setPen(Qt::NoPen);
        p.drawEllipse(QPointF(width() / 2.0, height() * 0.72), 60, 60);
    }
    void mouseReleaseEvent(QMouseEvent *) override { ++m_taps; update(); }
    void touchEvent(QTouchEvent *e) override
    {
        if (e->type() == QEvent::TouchBegin && !e->points().isEmpty()) {
            // Tests compare this with where they touched (surface coordinates).
            const QPointF pos = e->points().first().position();
            fprintf(stdout, "tessera-testclient: touch %.1f,%.1f\n", pos.x(), pos.y());
            fflush(stdout);
        }
        if (e->type() == QEvent::TouchEnd) {
            ++m_taps;
            update();
        }
        e->accept();
    }
    void resizeEvent(QResizeEvent *) override
    {
        fprintf(stdout, "tessera-testclient: %s %dx%d\n", m_tag, width(), height());
        fflush(stdout);
    }

private:
    const char *m_tag;
    int m_taps = 0;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QGuiApplication::setDesktopFileName(QStringLiteral("org.tessera.TestClient"));
    const QStringList args = app.arguments();
    TestWindow w;
    w.resize(360, 640);
    if (args.contains(QStringLiteral("--fullscreen")))
        w.showFullScreen();
    else if (args.contains(QStringLiteral("--maximized")))
        w.showMaximized();
    else
        w.show();

    TestWindow dialog("dialog size");
    if (args.contains(QStringLiteral("--dialog"))) {
        dialog.setTitle(QStringLiteral("Tessera Test Dialog"));
        dialog.setTransientParent(&w);
        dialog.resize(280, 200);
        QTimer::singleShot(500, &dialog, [&dialog] { dialog.show(); });
        QTimer::singleShot(1500, &dialog, [&dialog] {
            dialog.close();
            fprintf(stdout, "tessera-testclient: dialog closed\n");
            fflush(stdout);
        });
    }
    return app.exec();
}
