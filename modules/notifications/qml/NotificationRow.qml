// NotificationRow - one swipeable notification in a list (spec lockscreen.md 7).
//
// Swipe left: the card follows the finger 1:1 and reveals "Options" and "Clear"
// on the platter material. Release past half the reveal width keeps them open;
// past 60 % of the card width the "Clear" button stretches over the whole strip
// and letting go clears the notification. Swipe right shows "Open" and opens
// the app when released far enough. Press: the card sinks to 0.97; hold 500 ms
// for the long look. Everything is spring driven and interruptible.
import QtQuick
import Tessera.Core

Item {
    id: root

    property var notification: ({})
    property string style: "material"
    // Disable the swipe (e.g. while the list is a collapsed stack peek).
    property bool swipeEnabled: true
    // MaterialBackdrop for the card and the swipe buttons (null: each blurs on its own).
    property Item sharedBackdrop: null

    readonly property real buttonWidth: NotificationActions.swipeButtonWidth
    readonly property real buttonGap: NotificationActions.swipeButtonGap
    readonly property real revealWidth: 2 * buttonWidth + 2 * buttonGap
    readonly property real offset: slide.value
    readonly property bool revealed: slide.target <= -revealWidth + 1 && !clearing
    // Dragged past the full-swipe threshold: letting go clears.
    readonly property bool fullSwipe: _fullSwipe
    readonly property string appKey: notification.appKey || notification.group || ""
    readonly property bool muted: NotificationStore.mutedApps.indexOf(appKey) >= 0
    // True while the card slides out; the row stays alive until the clear is reported.
    property bool clearing: false
    readonly property Item cardItem: card
    readonly property Item icon: card.iconItem
    readonly property Item optionsItem: optionsButton
    // Finger down without moving (a drag, a scroll or the long look lifts the card again).
    readonly property bool pressed: cardTap.pressed && !drag.active && !_pressMoved
    readonly property bool _pressMoved: cardTap.pressed
        && Math.hypot(cardTap.point.position.x - cardTap.point.pressPosition.x,
                      cardTap.point.position.y - cardTap.point.pressPosition.y) > Theme.edge.dragThreshold

    signal tapped()
    signal cleared()
    // Long press: open the long look with the full text and the actions.
    signal expandRequested()
    // "Options" in the revealed strip: the list opens the options menu under this row.
    signal optionsRequested()
    // Another row of the list started a swipe (the list closes the others).
    signal swipeStarted()

    implicitHeight: card.implicitHeight
    height: implicitHeight

    property bool _fullSwipe: false
    readonly property real _fullThreshold: -width * 0.6

    // Screen readers: "Messages, Alex, See you at 8?, now"; press opens, the gestures have
    // accessible actions (spec 15).
    Accessible.role: Accessible.Button
    Accessible.name: [card.notification.appName || "", card.shownTitle, card.shownBody,
                      NotificationActions.relativeTime(card.notification.time)]
                     .filter(function (t, i, all) { return t && t.length > 0 && (i === 0 || t !== all[i - 1]) })
                     .join(", ")
    Accessible.onPressAction: root.tapped()
    Accessible.onDecreaseAction: root.reveal()     // "Options" / "Clear" revealed
    Accessible.onIncreaseAction: root.expandRequested()   // "Show more" (long look)

    function close(): void { slide.animateTo(0) }
    function reveal(): void {
        slide.animateTo(-revealWidth)
        Haptics.selection()
    }

    SpringValue { id: slide; preset: Motion.snappy }
    // Width of the Clear button while the full swipe stretches it (spring).
    SpringValue { id: stretch; preset: Motion.snappy }
    SpringValue { id: press; preset: NotificationActions.pressSpring }

    on_FullSwipeChanged: stretch.animateTo(_fullSwipe ? 1 : 0)
    onPressedChanged: press.animateTo(pressed ? 1 : 0)

    // Revealed buttons sit behind the card's trailing edge, right aligned.
    Item {
        id: strip
        objectName: "swipeStrip"
        x: root.width + root.offset + root.buttonGap
        width: Math.max(0, -root.offset - root.buttonGap)
        height: root.height
        visible: root.offset < -1
        readonly property real appear: Motion.clamp(-root.offset / (root.revealWidth * 0.5), 0, 1)
        readonly property real buttonHeight: Math.max(56, Math.min(96, root.height))

        Item {
            id: optionsButton
            objectName: "optionsButton"
            width: root.buttonWidth
            height: strip.buttonHeight
            y: (root.height - height) / 2
            x: strip.width - 2 * root.buttonWidth - root.buttonGap
            opacity: strip.appear * (1 - stretch.value)
            scale: 0.8 + 0.2 * strip.appear
            visible: opacity > 0.01
            Material { anchors.fill: parent; backdrop: root.sharedBackdrop; kind: "regular"; radius: Theme.radius.banner }
            ShellText {
                anchors.centerIn: parent
                text: qsTr("Options")
                font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
                color: Theme.label
            }
            TapHandler {
                gesturePolicy: TapHandler.ReleaseWithinBounds
                enabled: root.revealed
                onTapped: root.optionsRequested()
            }
        }
        Item {
            id: clearButton
            objectName: "clearButton"
            readonly property real restX: strip.width - root.buttonWidth
            x: restX * (1 - stretch.value)
            width: root.buttonWidth + (strip.width - root.buttonWidth) * stretch.value
            height: strip.buttonHeight
            y: (root.height - height) / 2
            opacity: strip.appear
            scale: 0.8 + 0.2 * strip.appear
            Material { anchors.fill: parent; backdrop: root.sharedBackdrop; kind: "regular"; radius: Theme.radius.banner }
            ShellText {
                anchors.centerIn: parent
                text: qsTr("Clear")
                font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
                color: Theme.label
            }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; enabled: root.revealed; onTapped: root.clearNow() }
        }
    }

    // "Open" behind the leading edge while the card is pulled to the right.
    ShellText {
        objectName: "openHint"
        x: Theme.spacing.l
        anchors.verticalCenter: card.verticalCenter
        visible: root.offset > 1
        opacity: Motion.clamp(root.offset / (root.width * 0.2), 0, 1)
        text: qsTr("Open")
        font: NotificationActions.weighted(Theme.subheadline, Font.DemiBold)
        color: Theme.onWallpaper
    }

    function clearNow(): void {
        clearing = true
        _fullSwipe = false
        slide.animateTo(-root.width - Theme.spacing.xxl, Math.min(slide.velocity, 0))
        clearTimer.restart()
    }
    // Clear after `ms` (a group clear lets its cards leave one after the other).
    function clearLater(ms: var): void {
        if (ms <= 0) {
            clearNow()
            return
        }
        clearing = true
        staggerTimer.interval = ms
        staggerTimer.restart()
    }
    Timer {
        id: staggerTimer
        onTriggered: {
            root.clearing = false
            root.clearNow()
        }
    }
    // Let the swipe-out spring play before the row disappears from the model.
    Timer {
        id: clearTimer
        interval: Motion.normal
        onTriggered: {
            root.clearing = false
            root.cleared()
        }
    }

    NotificationCard {
        id: card
        objectName: "notificationCard"
        width: root.width
        x: root.offset
        notification: root.notification
        style: root.style
        sharedBackdrop: root.sharedBackdrop
        scale: 1 - (1 - NotificationActions.pressedScale) * Math.max(0, press.value)

        TapHandler {
            id: cardTap
            gesturePolicy: TapHandler.ReleaseWithinBounds
            longPressThreshold: 0.5
            onLongPressed: {
                if (!root.revealed && !root.clearing && Math.abs(root.offset) < 1) {
                    Haptics.impact(Haptics.Medium)
                    root.expandRequested()
                }
            }
            onTapped: {
                if (root.clearing)
                    return
                if (Math.abs(slide.target) > 1)
                    root.close()
                else
                    root.tapped()
            }
        }

        DragHandler {
            id: drag
            enabled: root.swipeEnabled
            xAxis.enabled: true
            yAxis.enabled: false
            target: null
            dragThreshold: Theme.edge.dragThreshold
            // Axis lock: a drag that is mostly vertical is not ours (the list scrolls instead).
            // A horizontal one is, and then nothing below (home pager, sheet shield, unlock
            // gesture) may take it over.
            property bool vertical: false
            grabPermissions: vertical ? (PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything)
                                      : PointerHandler.CanTakeOverFromAnything
            property real startOffset: 0
            property real lastMove: 0
            onActiveChanged: {
                if (active) {
                    var dx = centroid.position.x - centroid.pressPosition.x
                    var dy = centroid.position.y - centroid.pressPosition.y
                    vertical = Math.abs(dy) > 1.2 * Math.abs(dx)
                    startOffset = slide.value
                    if (!vertical)
                        root.swipeStarted()
                    return
                }
                if (vertical) {
                    vertical = false
                    return
                }
                // The finger velocity goes to the spring (zero if it rested before lifting).
                var v = Date.now() - lastMove > 80 ? 0 : slide.velocity
                var projected = Motion.project(root.offset, v, 0.998)
                if (root.offset > 0) {
                    slide.animateTo(0, v)
                    root._fullSwipe = false
                    if (projected > root.width * 0.35)
                        root.tapped()
                    return
                }
                // A flick only clears once the card is already past the buttons (a moderate
                // swipe that would project far shows them instead).
                if ((projected < root._fullThreshold && root.offset < -root.revealWidth) || root.offset < -root.width * 0.55) {
                    root.clearNow()
                } else if (projected < -root.revealWidth * 0.5) {
                    root._fullSwipe = false
                    slide.animateTo(-root.revealWidth, v)
                    Haptics.selection()
                } else {
                    root._fullSwipe = false
                    slide.animateTo(0, v)
                }
            }
            onTranslationChanged: {
                if (!active || vertical)
                    return
                lastMove = Date.now()
                var x = startOffset + translation.x
                // Rubber band when pulled right of rest (the "Open" side).
                slide.snapTo(x > 0 ? Motion.rubberBand(x, root.width * 0.5, 0.55) : x)
                root._fullSwipe = x < root._fullThreshold
            }
        }
    }
}
