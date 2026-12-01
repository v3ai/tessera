// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QJSValue>
#include <QPointF>
#include <QQuickItem>
#include <QVector>
#include <QtQml/qqmlregistration.h>

class QPointerEvent;

// KitDragFilter - sees the touches of its children before they do and takes a vertical drag
// away from them when `wants(dx, dy, pressX, pressY)` says so (the way a Flickable takes a drag
// away from its delegates). Used by Sheet: the whole sheet drags, and it leaves the gesture to a
// scrolling list inside it or takes it, depending on the detent and the list's position.
//
//   KitDragFilter { anchors.fill: parent
//       wants: (dx, dy, px, py) => dy > 0          // asked once per gesture, after `threshold`
//       onStarted: ...; onTranslationChanged: ...; onFinished: (velocity) => ... }
//
// Presses that land on no child are taken directly unless `takesEmptyPresses` is false (then
// they fall through to whatever is below). A mostly horizontal move is never taken.
// Positions are tracked in scene space, so moving the filter under the finger does not feed back.
class KitDragFilter : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal threshold READ threshold WRITE setThreshold NOTIFY thresholdChanged)
    Q_PROPERTY(QJSValue wants READ wants WRITE setWants NOTIFY wantsChanged)
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)
    Q_PROPERTY(bool pressed READ pressed NOTIFY pressedChanged)
    Q_PROPERTY(qreal translation READ translation NOTIFY translationChanged)
    Q_PROPERTY(bool takesEmptyPresses READ takesEmptyPresses WRITE setTakesEmptyPresses NOTIFY takesEmptyPressesChanged)

public:
    explicit KitDragFilter(QQuickItem *parent = nullptr);

    qreal threshold() const { return m_threshold; }
    void setThreshold(qreal t);
    QJSValue wants() const { return m_wants; }
    void setWants(const QJSValue &w);
    bool active() const { return m_active; }
    bool pressed() const { return m_tracking; }
    qreal translation() const { return m_translation; }
    bool takesEmptyPresses() const { return m_takesEmpty; }
    void setTakesEmptyPresses(bool on);
    // Finger velocity in px/s over the last 100 ms (0 when the finger rested for 80 ms).
    Q_INVOKABLE qreal velocity() const;

Q_SIGNALS:
    void thresholdChanged();
    void wantsChanged();
    void activeChanged();
    void pressedChanged();
    void translationChanged();
    void takesEmptyPressesChanged();
    void started();
    void finished(qreal velocity);

protected:
    bool childMouseEventFilter(QQuickItem *item, QEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;
    void touchEvent(QTouchEvent *event) override;
    void touchUngrabEvent() override;

private:
    bool handle(QPointerEvent *event, bool direct);
    bool decide(qreal dx, qreal dy);
    void sample(qreal y);
    void end(bool withVelocity);

    qreal m_threshold = 8;
    QJSValue m_wants;
    bool m_tracking = false;
    bool m_decided = false;
    bool m_active = false;
    bool m_takesEmpty = true;
    int m_pointId = -1;
    QPointF m_pressScene;
    QPointF m_pressLocal;
    qreal m_startDy = 0;
    qreal m_translation = 0;
    struct Sample
    {
        qint64 t;
        qreal y;
    };
    QVector<Sample> m_samples;
    QElapsedTimer m_clock;
};
