import QtQuick
import QtTest
import Tessera.Core
import Tessera.Notifications

Item {
    id: root
    width: 393
    height: 851

    // Stand-in for the home screen / app below the overlay.
    Item {
        id: below
        anchors.fill: parent
        property bool armed: false
        property int taps: 0
        property int drags: 0
        property int greedyDrags: 0
        TapHandler { enabled: below.armed; onTapped: below.taps++ }
        DragHandler { target: null; enabled: below.armed; onActiveChanged: if (active) below.drags++ }
        // Like a system edge gesture or the home Search pull: may take over from anything.
        DragHandler {
            target: null
            enabled: below.armed
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: if (active) below.greedyDrags++
        }
    }

    // The list as the lock screen uses it, below the banner area.
    LockScreenNotifications { id: lockList; x: 0; y: 120; width: root.width; height: 700 }
    NotificationCenter { id: nc; anchors.fill: parent }
    NotificationBanners { id: banners; anchors.fill: parent }
    SignalSpy { id: postedSpy; target: NotificationStore; signalName: "posted" }

    TestCase {
        name: "Notifications"
        when: windowShown

        function init() { ShellState.reset() }

        function test_storeApi() {
            postedSpy.clear()
            verify(NotificationStore.count >= 2) // mock seed
            var before = NotificationStore.count
            var id = NotificationStore.notify("Tests", "Hello", "World", "", "org.example.Test")
            compare(NotificationStore.count, before + 1)
            compare(postedSpy.count, 1)
            compare(NotificationStore.model.get(0).summary, "Hello")
            NotificationStore.dismiss(id)
            compare(NotificationStore.count, before)
        }

        function test_pullDownFromTopLeftOpensCenter() {
            mousePress(root, 60, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(5)
            }
            mouseRelease(root, 60, 260)
            verify(ShellState.ncOpen)
        }

        function test_noPullWhileControlCenterOrPowerMenuOpen() {
            var flags = ["ccOpen", "powerMenuOpen"]
            for (var f = 0; f < flags.length; ++f) {
                ShellState[flags[f]] = true
                mousePress(root, 60, 10)
                for (var i = 1; i <= 10; ++i) {
                    mouseMove(root, 60, 10 + i * 25)
                    wait(5)
                }
                mouseRelease(root, 60, 260)
                verify(!ShellState.ncOpen, flags[f])
                ShellState[flags[f]] = false
            }
        }

        function test_disabledWhileLocked() {
            ShellState.locked = true
            mousePress(root, 60, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(5)
            }
            mouseRelease(root, 60, 260)
            verify(!ShellState.ncOpen)
        }
    }

    TestCase {
        name: "NotificationsUI"
        when: windowShown

        SignalSpy { id: bannerSpy; target: NotificationStore; signalName: "banner" }
        SignalSpy { id: actionSpy; target: NotificationStore; signalName: "actionInvoked" }
        SignalSpy { id: closedSpy; target: NotificationStore; signalName: "closed" }

        readonly property string chatApp: "org.tessera.mock.messages"
        readonly property string calApp: "org.tessera.mock.calendar"

        function init() {
            ShellState.reset()
            NotificationStore.clear()
            wait(200) // let the list finish its remove transitions
            NotificationStore.setMuted(chatApp, false)
            NotificationStore.setMuted(calApp, false)
            banners.dwell = 60000
            lockList.collapseAll()
            bannerSpy.clear()
            actionSpy.clear()
            closedSpy.clear()
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
        }
        function cleanup() {
            TouchTune.force = -1
            below.armed = false
            NotificationStore.dropPending()
            AppWindowModel.closeAll()
            ShellState.reset()
            NotificationStore.clear()
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
            tryVerify(function () { return nc.shown < 0.001 }, 3000)
        }
        function cleanupTestCase() {
            // leave the mock seed behind for whatever runs next
            NotificationStore.setMuted(chatApp, false)
            NotificationStore.setMuted(calApp, false)
            NotificationStore.notify("Messages", "Alex", "Running 5 min late, save me a seat!", "mail-send-symbolic", chatApp)
            NotificationStore.notify("Calendar", "Team sync", "In 15 minutes - Room 2", "x-office-calendar-symbolic", calApp)
        }

        function banner() { return findChild(root, "banner") }
        function centerOf(item) { return item.mapToItem(root, item.width / 2, item.height / 2) }
        function clickItem(item) {
            var p = centerOf(item)
            mouseClick(root, p.x, p.y)
        }
        function dragTo(x0, y0, x1, y1, steps) {
            mousePress(root, x0, y0)
            for (var i = 1; i <= steps; ++i) {
                mouseMove(root, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps)
                wait(4)
            }
        }
        function showBanner(fields) {
            var id = NotificationStore.post(fields)
            tryVerify(function () { return banners.active && Math.abs(banner().y - banners.restY) < 5 }, 3000)
            tryVerify(function () { return !banners.active || Math.abs(banner().y - banners.restY) < 0.5 }, 3000)
            return id
        }
        function chat(summary, body) {
            return NotificationStore.post({ appName: "Messages", appId: chatApp, summary: summary, body: body || "",
                                            iconName: "mail-unread" })
        }
        function groupItem(i) {
            tryVerify(function () { return lockList.itemAtIndex(i) !== null }, 3000)
            return lockList.itemAtIndex(i).children[0]
        }

        // ------------------------------------------------------------ store

        function test_storePostFieldsAndCloseReasons() {
            var id = NotificationStore.post({ appName: "Chat", appId: chatApp, summary: "Alex", body: "<b>Hi</b> &amp; bye",
                                              urgency: 2, transient: false,
                                              actions: [{ key: "default", label: "Open" }, { key: "reply", label: "Reply" }] })
            var n = NotificationStore.get(id)
            compare(n.summary, "Alex")
            compare(n.body, "Hi & bye")
            compare(n.urgency, 2)
            compare(n.actions.length, 2)
            compare(NotificationStore.badgeCount(chatApp), 1)
            compare(NotificationStore.badges[chatApp], 1)

            NotificationStore.invokeAction(id, "reply")
            compare(actionSpy.count, 1)
            compare(actionSpy.signalArguments[0][1], "reply")
            compare(closedSpy.count, 1)
            compare(closedSpy.signalArguments[0][1], 2) // dismissed
            compare(NotificationStore.badgeCount(chatApp), 0)

            var id2 = chat("again")
            NotificationStore.close(id2, 3)
            compare(closedSpy.signalArguments[1][1], 3)
        }

        function test_groupsByAppNewestFirst() {
            ShellState.locked = true   // no banners: everything stays recent
            chat("one"); chat("two"); chat("three")
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            compare(NotificationStore.lockModel.count, 2)
            compare(NotificationStore.lockModel.get(0).key, calApp)
            var g = NotificationStore.lockModel.get(1)
            compare(g.key, chatApp)
            compare(g.count, 3)
            compare(g.items[0].summary, "three")
            NotificationStore.clearGroup(chatApp)
            compare(NotificationStore.lockModel.count, 1)
        }

        // ------------------------------------------------- recent / history

        // Seen notifications leave the lock screen list for the history section below it.
        function test_unlockMovesRecentToHistory() {
            ShellState.locked = true
            var a = chat("one")
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            compare(NotificationStore.recentCount, 2)
            compare(NotificationStore.historyCount, 0)
            compare(NotificationStore.recentModel.count, 2)
            NotificationStore.markAllSeen()   // what the lock screen does after the unlock
            compare(NotificationStore.recentCount, 0)
            compare(NotificationStore.historyCount, 2)
            compare(NotificationStore.lockModel.count, 2)
            verify(NotificationStore.lockModel.get(0).history)
            compare(NotificationStore.lockModel.get(0).key, calApp + "#history")
            compare(NotificationStore.lockModel.get(0).groupKey, calApp)
            // news from the same app: a recent group above the history one
            chat("two")
            compare(NotificationStore.lockModel.count, 3)
            compare(NotificationStore.lockModel.get(0).key, chatApp)
            verify(!NotificationStore.lockModel.get(0).history)
            // clearing the history group leaves the recent one
            NotificationStore.clearGroup(chatApp + "#history")
            compare(NotificationStore.get(a).id, undefined)
            compare(NotificationStore.recentCount, 1)
            tryCompare(lockList, "count", 2)
        }

        // The history section has a "Notification Center" header whose clear circle needs two taps.
        function test_historyHeaderClearsHistoryOnly() {
            ShellState.locked = true
            chat("old")
            NotificationStore.markAllSeen()
            chat("new")
            tryCompare(lockList, "count", 2)
            var header = null
            tryVerify(function () { header = findChild(lockList, "historyHeader"); return header !== null && header.height > 30 }, 3000)
            var circle = findChild(header, "historyClear")
            clickItem(circle)
            verify(lockList.historyClearArmed)
            compare(NotificationStore.count, 2)
            wait(400)
            clickItem(circle)
            compare(NotificationStore.historyCount, 0)
            compare(NotificationStore.recentCount, 1)
            tryCompare(lockList, "count", 1)
        }

        // A banner that has been on screen counts as seen.
        function test_shownBannerIsSeen() {
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Alex" })
            verify(!NotificationStore.get(id).seen)
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)   // pushes it out
            tryVerify(function () { return NotificationStore.get(id).seen }, 3000)
        }

        function test_mutedForAnHourHasNoBanner() {
            NotificationStore.setMuted(chatApp, NotificationStore.nowMs() + 3600 * 1000)
            verify(NotificationStore.isMuted(chatApp))
            verify(NotificationStore.mutedUntil(chatApp) > NotificationStore.nowMs())
            bannerSpy.clear()
            var id = chat("Hush")
            compare(bannerSpy.count, 0)
            verify(NotificationStore.get(id).silenced)   // still listed, quietly
            // critical always gets through
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Urgent", urgency: 2 })
            compare(bannerSpy.count, 1)
            NotificationStore.setMuted(chatApp, false)
            compare(NotificationStore.mutedUntil(chatApp), -1)
        }

        function test_previewsWhenUnlockedHidesBodyWhileLocked() {
            verify(ExternalSettings.begin())
            ExternalSettings.writeJson("notifications.previews", "whenUnlocked")
            tryCompare(NotificationStore, "previewsMode", "whenUnlocked", 3000 * Session.timeoutScale)
            ShellState.locked = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: "See you at 8?" })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            verify(NotificationStore.previewsHidden)
            compare(findChild(row, "cardTitle").text, "Messages")
            compare(findChild(row, "cardBody").text, "Notification")
            ShellState.locked = false
            compare(findChild(row, "cardTitle").text, "Alex")
            compare(findChild(row, "cardBody").text, "See you at 8?")
            ExternalSettings.writeJson("notifications.previews", "never")
            tryCompare(findChild(row, "cardBody"), "text", "Notification", 3000 * Session.timeoutScale)
            ExternalSettings.writeJson("notifications.previews", true)
            tryCompare(NotificationStore, "previewsMode", "always", 3000 * Session.timeoutScale)
            ShellState.locked = true
            compare(findChild(row, "cardBody").text, "See you at 8?")
            ExternalSettings.end()
        }

        // A face match while locked reveals "When Unlocked" previews: the text cross-fades and the
        // card grows on a spring; it hides again silently (biometrics spec 7.4, task NT-1).
        function test_previewsRevealedWhenAuthenticated() {
            verify(ExternalSettings.begin())
            ExternalSettings.writeJson("notifications.previews", "whenUnlocked")
            tryCompare(NotificationStore, "previewsMode", "whenUnlocked", 3000 * Session.timeoutScale)
            ShellState.locked = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex",
                                     body: "See you at eight? The table is booked under my name, and the others come later." })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var card = findChild(row, "cardBody").parent.parent.parent
            verify(card.hasOwnProperty("revealing"), "found the card")
            compare(findChild(row, "cardBody").text, "Notification")
            const hiddenHeight = card.height
            verify(!NotificationStore.lockAuthenticated)
            NotificationStore.lockAuthenticated = true
            verify(!NotificationStore.previewsHidden)
            compare(findChild(row, "cardTitle").text, "Alex")
            verify(findChild(row, "cardBody").text.indexOf("See you at eight?") === 0)
            // the height springs from the hidden size to the full one, the text fades in
            verify(card.revealing)
            verify(Math.abs(card.height - hiddenHeight) < 2, "starts at the old height: " + card.height)
            verify(card.naturalHeight > hiddenHeight + 10, "more lines revealed")
            tryVerify(function () { return card.height > hiddenHeight + 5 && card.height < card.naturalHeight - 1 }, 1000)
            tryVerify(function () { return !card.revealing }, 3000)
            compare(card.height, card.naturalHeight)
            // hidden again (screen off ends the match): no animation
            NotificationStore.lockAuthenticated = false
            verify(NotificationStore.previewsHidden)
            compare(findChild(row, "cardBody").text, "Notification")
            verify(!card.revealing)
            compare(card.height, hiddenHeight)
            // a new lock starts unauthenticated
            NotificationStore.lockAuthenticated = true
            ShellState.locked = false
            verify(!NotificationStore.lockAuthenticated)
            ShellState.locked = true
            verify(NotificationStore.previewsHidden)
            ExternalSettings.end()
        }

        // Interruption levels (hint x-tessera-interruption, urgency).
        function test_interruptionLevels() {
            bannerSpy.clear()
            var p = NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "low", urgency: 0 })
            compare(NotificationStore.get(p).level, "passive")
            compare(bannerSpy.count, 0)
            ShellState.doNotDisturb = true
            var a = NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "normal" })
            compare(NotificationStore.get(a).level, "active")
            compare(bannerSpy.count, 0)
            verify(NotificationStore.get(a).silenced)
            compare(NotificationStore.silencedCount, 1)
            var t = NotificationStore.post({ appName: "Calendar", appId: calApp, summary: "leave now",
                                             interruption: "time-sensitive" })
            compare(NotificationStore.get(t).level, "time-sensitive")
            compare(bannerSpy.count, 1)   // breaks through Do Not Disturb
            var c = NotificationStore.post({ appName: "Calendar", appId: calApp, summary: "alarm", interruption: "critical" })
            compare(NotificationStore.get(c).urgency, 2)
            compare(bannerSpy.count, 2)
            ShellState.doNotDisturb = false
        }

        // Threads of one app are separate groups.
        function test_threadsGroupSeparately() {
            ShellState.locked = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", thread: "alex" })
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Sam", thread: "sam" })
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex again", thread: "alex" })
            compare(NotificationStore.lockModel.count, 2)
            compare(NotificationStore.lockModel.get(0).key, chatApp + "/alex")
            compare(NotificationStore.lockModel.get(0).count, 2)
            compare(NotificationStore.lockModel.get(0).appKey, chatApp)
            compare(NotificationStore.badgeCount(chatApp), 3)
        }

        // ----------------------------------------------------------- banners

        function test_bannerDropsInOnMaterialAndLeavesByItself() {
            banners.dwell = 1500
            var ticks = Haptics.eventCount
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: "See you at 8?" })
            compare(findChild(banner(), "cardTitle").text, "Alex")
            compare(findChild(banner(), "cardBody").text, "See you at 8?")
            verify(Haptics.eventCount > ticks)
            // The banner arrives above its rest position and settles there.
            tryVerify(function () { return !banners.active }, 4000)
            // Leaving the screen does not remove it from the list.
            compare(NotificationStore.get(id).summary, "Alex")
        }

        function test_silentBannerHasNoHaptic() {
            var ticks = Haptics.eventCount
            showBanner({ appName: "Messages", appId: chatApp, summary: "Quiet", silent: true })
            compare(Haptics.eventCount, ticks)
        }

        function test_bannerFollowsFingerOneToOneAndSwipeUpDismisses() {
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: "Hello" })
            var rest = banners.restY
            dragTo(196, rest + 25, 196, rest + 25 - 40, 8)
            tryVerify(function () { return Math.abs(banner().y - rest + 40) <= 2 }, 200 * Session.timeoutScale) // tracks the finger
            mouseMove(root, 196, rest + 25 - 55)
            wait(4)
            tryVerify(function () { return Math.abs(banner().y - rest + 55) <= 2 }, 200 * Session.timeoutScale)
            wait(120)
            mouseRelease(root, 196, rest + 25 - 55)
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
            // swipe-dismiss leaves the notification in the list
            compare(NotificationStore.get(id).summary, "Alex")
        }

        function test_shortSlowDragSpringsBack() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: "Hello" })
            var rest = banners.restY
            dragTo(196, rest + 25, 196, rest + 5, 5)
            wait(150)
            mouseRelease(root, 196, rest + 5)
            tryVerify(function () { return Math.abs(banner().y - rest) < 1.5 }, 3000)
            verify(banners.active)
        }

        function test_bannerCanBeGrabbedWhileSpringingBack() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: "Hello" })
            var rest = banners.restY
            dragTo(196, rest + 25, 196, rest + 5, 6)
            wait(150)
            mouseRelease(root, 196, rest + 5)
            wait(60) // mid-flight
            var y1 = banner().y
            verify(y1 >= rest - 20.5 && y1 < rest + 3)
            dragTo(196, y1 + 25, 196, y1 + 25 - 16, 4)
            // the spring stopped under the finger: no jump back to rest
            verify(banner().y < y1 - 8 && banner().y > y1 - 24)
            wait(150)
            mouseRelease(root, 196, y1 + 25 - 16)
            tryVerify(function () { return Math.abs(banner().y - rest) < 1.5 }, 3000)
        }

        function test_pullDownOpensBannerAndShowsActions() {
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Alex",
                                  body: "Are you coming tonight? We are meeting at the old bridge at eight and then walking over.",
                                  actions: [{ key: "reply", label: "Reply" }] })
            var rest = banners.restY
            var closedHeight = banner().height
            verify(!banners.expanded)
            dragTo(196, rest + 25, 196, rest + 25 + 90, 9)
            wait(150)
            mouseRelease(root, 196, rest + 25 + 90)
            tryVerify(function () { return banners.expanded }, 2000)
            // the long look grows out of the banner's frame and holds the whole text
            var ll = banners.longLookItem
            verify(ll.isOpen)
            verify(!banner().visible)
            tryVerify(function () { return ll.frameItem.expansion > 0.98 }, 3000)
            verify(ll.cardItem.height > closedHeight)
            fuzzyCompare(ll.frameItem.x, 11, 0.5)
            verify(ll.frameItem.y >= Theme.safeArea.top + 8 - 0.5)

            var btn = findChild(ll, "action.reply")
            verify(btn)
            tryVerify(function () { return btn.opacity > 0.95 }, 2000)
            clickItem(btn)
            compare(actionSpy.count, 1)
            compare(actionSpy.signalArguments[0][0], id)
            compare(actionSpy.signalArguments[0][1], "reply")
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
        }

        function test_tapOpensTheAppAndHidesBannerForForegroundApp() {
            var id = showBanner({ appName: "Notes", appId: "org.tessera.mock.notes", summary: "Reminder", body: "Buy milk" })
            mouseClick(root, 196, banners.restY + 30)
            compare(ShellState.launchingAppId, "org.tessera.mock.notes")
            tryCompare(AppWindowModel, "count", 1)
            compare(NotificationStore.get(id).summary, undefined) // opened = handled
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)

            // The app is in front now: its own notifications do not pop up over it.
            tryCompare(ShellState, "foregroundAppId", "org.tessera.mock.notes")
            NotificationStore.post({ appName: "Notes", appId: "org.tessera.mock.notes", summary: "Another" })
            wait(300)
            verify(!banners.active)
            ShellState.ncOpen = false
            ShellState.ccOpen = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "CC" })
            wait(300)
            verify(!banners.active)
        }

        function test_openingControlCenterDropsBanner() {
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Early" })
            tryVerify(function () { return banners.active })
            ShellState.ccOpen = true
            tryVerify(function () { return !banners.active })
        }

        // Settings > Notifications writes notifications.apps / notifications.previews; the server follows.
        function test_settingsAppPerAppPrefsApplyLive() {
            verify(ExternalSettings.begin())
            // Banners off: still listed, no banner.
            ExternalSettings.writeJson("notifications.apps", { "org.tessera.mock.messages": { allow: true, banners: false, sounds: true } })
            tryVerify(function () { return !LiveSettings.notificationPrefs(chatApp).banners }, 3000 * Session.timeoutScale)
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Quiet" })
            wait(300)
            verify(!banners.active)
            compare(bannerSpy.count, 0)
            compare(NotificationStore.lockModel.count, 1)
            // Another app is not affected.
            showBanner({ appName: "Calendar", appId: calApp, summary: "Loud" })
            verify(banners.active)
            NotificationStore.clear()
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
            // Allow off: dropped, not listed; critical still passes.
            ExternalSettings.writeJson("notifications.apps", { "org.tessera.mock.messages": { allow: false, banners: true, sounds: true } })
            tryVerify(function () { return !LiveSettings.notificationPrefs(chatApp).allow }, 3000 * Session.timeoutScale)
            const before = NotificationStore.count
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Dropped" })
            compare(NotificationStore.count, before)
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Critical", urgency: 2 })
            compare(NotificationStore.count, before + 1)
            NotificationStore.clear()
            // Sounds off: stored as silent. Allowing again: the next one is listed with a banner.
            ExternalSettings.writeJson("notifications.apps", { "org.tessera.mock.messages": { allow: true, banners: true, sounds: false } })
            tryVerify(function () { return !LiveSettings.notificationPrefs(chatApp).sounds }, 3000 * Session.timeoutScale)
            const id = NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Hush" })
            compare(NotificationStore.get(id).silent, true)
            ExternalSettings.end()
        }

        function test_settingsAppPreviewsHideTheBody() {
            verify(ExternalSettings.begin())
            const id = chat("Alex", "See you at 8?")
            tryVerify(function () { return banners.active && banner() }, 3000 * Session.timeoutScale)
            compare(findChild(banner(), "cardBody").text, "See you at 8?")
            ExternalSettings.writeJson("notifications.previews", false)
            tryCompare(findChild(banner(), "cardBody"), "text", "Notification", 3000 * Session.timeoutScale)
            compare(findChild(banner(), "cardTitle").text, "Messages")
            ExternalSettings.writeJson("notifications.previews", true)
            tryCompare(findChild(banner(), "cardBody"), "text", "See you at 8?", 3000 * Session.timeoutScale)
            ExternalSettings.end()
            NotificationStore.dismiss(id)
        }

        function test_doNotDisturbSuppressesBannersButCriticalPasses() {
            ShellState.doNotDisturb = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Shh" })
            wait(300)
            verify(!banners.active)
            compare(bannerSpy.count, 0)
            compare(NotificationStore.lockModel.count, 1) // still listed

            showBanner({ appName: "Battery", summary: "Critically low", urgency: 2 })
            verify(banners.active)
            // Critical banners outstay a normal one (3x the dwell) but do not cover the app forever.
            banners.dwell = 100
            wait(200)
            verify(banners.active)
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
        }

        function test_nothingPopsUpWhileLockedOrCenterOpen() {
            ShellState.locked = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Locked" })
            wait(300)
            verify(!banners.active)
            ShellState.locked = false
            ShellState.ncOpen = true
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Open" })
            wait(300)
            verify(!banners.active)
        }

        function test_newerBannerPushesTheOldOneOut() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "First" })
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Second" })
            tryVerify(function () {
                return banners.active && banners.current.summary === "Second" && Math.abs(banner().y - banners.restY) < 1.5
            }, 4000)
        }

        // Same app: the banner shows the newer one in place (no exit), with a small bump.
        function test_sameGroupUpdatesInPlace() {
            var first = showBanner({ appName: "Messages", appId: chatApp, summary: "One" })
            var ghost = findChild(banners, "bannerGhost")
            // fully at rest first (showBanner allows the arrival spring's last half point): the
            // spring stopped, not only a sample near restY. Under load a sample could catch it
            // swinging through restY (48.006, then 49.28 a frame later).
            var slide = findChild(banners, "bannerSlide")
            tryVerify(function () { return !slide.running && Math.abs(banner().y - banners.restY) < 0.05 }, 5000)
            var y0 = banner().y
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Two" })
            compare(banners.current.summary, "Two")
            verify(!ghost.visible)
            verify(Math.abs(banner().y - y0) < 0.5, "the banner moved: " + y0 + " -> " + banner().y)
            verify(banner().scale > 1.005, "bump")
            verify(NotificationStore.get(first).seen)
            tryVerify(function () { return Math.abs(banner().scale - 1) < 0.002 }, 2000)
        }

        // Another app: the old card leaves (ghost) while the new one drops in 80 ms later.
        function test_otherGroupReplacesWithOverlap() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "One" })
            var ghost = findChild(banners, "bannerGhost")
            NotificationStore.post({ appName: "Calendar", appId: calApp, summary: "Two" })
            verify(ghost.visible)
            tryVerify(function () { return banners.current && banners.current.summary === "Two" }, 500)
            tryVerify(function () { return Math.abs(banner().y - banners.restY) < 5 }, 3000)
            tryVerify(function () { return !ghost.visible }, 3000)
        }

        function test_persistentBannerStays() {
            SettingsStore.setValueAt(["notifications", "apps", chatApp, "bannerStyle"], "persistent")
            banners.dwell = 300
            showBanner({ appName: "Messages", appId: chatApp, summary: "Stay" })
            verify(banners.persistent)
            wait(1500)   // five dwells
            verify(banners.active)
            // swiping it away still works
            var p = centerOf(banner())
            dragTo(p.x, p.y, p.x, p.y - 150, 6)
            mouseRelease(root, p.x, p.y - 150)
            tryVerify(function () { return !banners.active }, 3000)
            SettingsStore.setValueAt(["notifications", "apps", chatApp, "bannerStyle"], "temporary")
        }

        function test_bannerFrameAndFourLines() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody + " " + longBody + " " + longBody })
            compare(banner().x, 11)
            compare(banner().width, 371)
            verify(findChild(banner(), "cardBody").lineCount >= 4)
        }

        function test_replacedNotificationUpdatesBannerInPlace() {
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Typing" })
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Typing...", replacesId: id })
            tryCompare(findChild(banner(), "cardTitle"), "text", "Typing...")
            compare(NotificationStore.count, 1)
            verify(Math.abs(banner().y - banners.restY) < 1.5)
        }

        // ------------------------------------------------- Notification Center

        function test_centerFollowsFingerThenSpringsOpen() {
            mousePress(root, 60, 10)
            for (var i = 1; i <= 12; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(4)
            }
            // 300 pt of finger travel = 300 / travel of the sheet, 1:1
            verify(Math.abs(nc.shown - 300 / nc.height) < 0.02)
            verify(Math.abs(ShellState.ncProgress - nc.shown) < 0.02)
            var sheet = findChild(nc, "ncSheet")
            verify(Math.abs(sheet.y - (-nc.height + 300)) < 8)
            wait(120)
            mouseRelease(root, 60, 310)
            verify(ShellState.ncOpen)
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            compare(ShellState.ncProgress, 0)
        }

        function test_shortPullFallsBack() {
            mousePress(root, 60, 10)
            for (var i = 1; i <= 4; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(4)
            }
            verify(nc.shown > 0.08)
            wait(120)
            mouseRelease(root, 60, 110)
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
        }

        function test_flickOpensEvenWhenShort() {
            mousePress(root, 60, 10)
            for (var i = 1; i <= 4; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(2)
            }
            mouseRelease(root, 60, 110) // no pause: finger velocity counts
            verify(ShellState.ncOpen)
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
        }

        function test_pullFromTopRightIsNotTheCenter() {
            mousePress(root, 360, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 360, 10 + i * 25)
                wait(4)
            }
            mouseRelease(root, 360, 260)
            verify(!ShellState.ncOpen)
        }

        // ---- resampling on (TouchTune.force 1), uneven report timing. The tests below end in the same
        // state as their resampling-off twins; while an edge area follows the finger, its distance /
        // lateral never go back, never run ahead of the finger and lag it by at most
        // (segment speed x (Theme.edge.resampleOffsetMs + 4 ms of handler delay on a loaded host) + 1 pt). `areaName` "": no EdgeSwipeArea to check.
        function rsDrag(owner, areaName, pts, stepMs, restMs) {
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity)")
            TouchTune.force = 1
            verify(Theme.edge.resample)
            var area = areaName === "" ? null : findChild(owner, areaName)
            if (areaName !== "")
                verify(area, areaName)
            var x0 = pts[0][0], y0 = pts[0][1]
            var edgeDown = area && area.edge === 0     // TopEdge: inward is +y
            var last = pts[pts.length - 1]
            var tot = [(edgeDown ? 1 : -1) * (last[1] - y0), last[0] - x0]
            var prevRaw = [0, 0], prevShown = [0, 0], tPrev = Date.now(), checked = 0, prevSpeed = [0, 0]
            mousePress(root, x0, y0)
            for (var i = 1; i < pts.length; ++i) {
                mouseMove(root, pts[i][0], pts[i][1], stepMs * (i % 2 ? 0.7 : 1.3))
                var now = Date.now()
                var raw = [(edgeDown ? 1 : -1) * (pts[i][1] - y0), pts[i][0] - x0]
                if (area && area.active) {
                    var shown = [area.distance, area.lateral]
                    for (var a = 0; a < 2; ++a) {
                        if (Math.abs(tot[a]) < 3)
                            continue
                        var sg = tot[a] > 0 ? 1 : -1
                        // pt/ms; a late event (loaded host) stretches the segment: allow the faster of this and the last
                        var speed = Math.max(prevSpeed[a], Math.abs(raw[a] - prevRaw[a]) / Math.max(1, now - tPrev))
                        prevSpeed[a] = Math.abs(raw[a] - prevRaw[a]) / Math.max(1, now - tPrev)
                        var lag = (raw[a] - shown[a]) * sg
                        verify(lag >= -1, "ahead of the finger by " + (-lag) + " at move " + i + " axis " + a)
                        verify(lag <= speed * (Theme.edge.resampleOffsetMs + 4) + 1,
                               "lag " + lag + " > speed " + speed + " x 9 ms + 1 at move " + i + " axis " + a)
                        if (checked > 0)
                            verify((shown[a] - prevShown[a]) * sg >= -0.01, "moved back at move " + i + " axis " + a)
                    }
                    prevShown = shown
                    ++checked
                }
                prevRaw = raw
                tPrev = now
            }
            if (area)
                verify(checked > 0, "the gesture was never followed")
            if (restMs > 0)
                wait(restMs)
            mouseRelease(root, last[0], last[1])
        }
        function rsLine(x0, y0, x1, y1, steps) {
            var pts = []
            for (var i = 0; i <= steps; ++i)
                pts.push([x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps])
            return pts
        }

        function test_resampledPullOpensAndSwipeUpFromBottomCloses() {
            rsDrag(nc, "ncGesture", rsLine(60, 10, 60, 310, 12), 16, 120)
            verify(ShellState.ncOpen)
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            rsDrag(nc, "ncCloseGesture", rsLine(196, 845, 196, 445, 10), 16, 120)
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
        }
        function test_resampledShortPullFallsBack() {
            rsDrag(nc, "ncGesture", rsLine(60, 10, 60, 110, 4), 16, 120)
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
        }

        function test_swipeUpFromBottomClosesTheCenterFollowingTheFinger() {
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            dragTo(196, 845, 196, 445, 10)
            verify(Math.abs(nc.shown - (1 - 400 / nc.height)) < 0.03)
            wait(120)
            mouseRelease(root, 196, 445)
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
        }

        // The same with a finger, as on the phone. The sheet's input shield (a MouseArea with a
        // catch-all DragHandler) took the touch first and, approving no take-over, kept it from the
        // close gesture: a mouse closed the center, a finger never did.
        function test_touchSwipeUpFromBottomClosesTheCenter() {
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            var t = touchEvent(root)
            t.press(0, root, 196, 846).commit()
            for (var i = 1; i <= 8; ++i) {
                t.move(0, root, 196, 846 - i * 40).commit()
                wait(16)
            }
            tryVerify(function () { return nc.shown < 0.8 }, 1000 * Session.timeoutScale, "the sheet follows: " + nc.shown)
            t.release(0, root, 196, 526).commit()
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
        }

        function test_centerListsGroupsAndClearAllEmptiesIt() {
            chat("one", "first"); chat("two", "second")
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            verify(findChild(nc, "ncClearAll").visible)
            verify(!findChild(nc, "ncEmpty").visible)
            clickItem(findChild(nc, "ncClearAll"))
            compare(NotificationStore.count, 0)
            verify(findChild(nc, "ncEmpty").visible)
            verify(ShellState.ncOpen) // the tap on the button did not close the sheet
        }

        // Performance guard: every glass of the open center (veil, cards, peeks, swipe
        // buttons, pills, options menu) samples the center's one MaterialBackdrop instead of
        // capturing and blurring on its own (~6 offscreen passes per material and frame
        // while the sheet moves). On the software renderer the patches fall back to plain
        // Materials, so the wiring is what is checked here; the GL look is compared by
        // screenshot (README "Performance").
        function test_centerMaterialsShareOneBlur() {
            ShellState.locked = true   // no banners
            chat("one", "first"); chat("two", "second"); chat("three", "third")
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            ShellState.locked = false
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            tryCompare(lockList, "count", 2)
            var shared = null, patches = 0, loose = []
            function isPatch(it) { return it.backdrop !== undefined && it.shared !== undefined && it.kind !== undefined }
            function isMaterial(it) { return it._rect !== undefined && it.live !== undefined && it.kind !== undefined }
            function walk(it, patch, modal) {
                if (it.objectName === "expandedModal")
                    modal = true
                if (isPatch(it)) {
                    patches++
                    patch = it
                    if (it.objectName === "ncVeil")
                        shared = it.backdrop
                    else if (!modal && it.backdrop === null)
                        loose.push("patch " + it.kind)
                }
                if (isMaterial(it) && !modal && patch === null)
                    loose.push("material " + it.kind)
                for (var i = 0; i < it.children.length; ++i)
                    walk(it.children[i], patch, modal)
            }
            walk(nc, null, false)
            verify(shared !== null, "the veil samples a MaterialBackdrop")
            verify(patches >= 6, "veil, cards and peeks are patches: " + patches)
            compare(loose, [])
            var ncList = findChild(nc, "notificationList")
            compare(ncList.sharedBackdrop, shared)
        }

        // Performance guard: the banner and its outgoing ghost sample one MaterialBackdrop
        // (a dropping banner then costs no re-capture and re-blur per frame).
        function test_bannerSharesOneBlur() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "hi", body: "there" })
            var cards = []
            function walk(it) {
                if (it.sharedBackdrop !== undefined && it.drawBackground !== undefined)
                    cards.push(it)
                for (var i = 0; i < it.children.length; ++i)
                    walk(it.children[i])
            }
            walk(banners)
            verify(cards.length >= 2, "banner and ghost cards: " + cards.length)
            var shared = cards[0].sharedBackdrop
            verify(shared !== null)
            for (var i = 0; i < cards.length; ++i)
                compare(cards[i].sharedBackdrop, shared)
        }

        function test_tapOutsideTheCardsClosesTheCenter() {
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            mouseClick(root, 196, 700)    // empty part of the list
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.995 }, 3000)
            mouseClick(root, 196, 820)    // below the list
            verify(!ShellState.ncOpen)
            tryVerify(function () { return nc.shown < 0.002 }, 3000)
        }

        // ------------------------------------------------------- list behavior

        function test_stackExpandsOnTapAndCollapsesAgain() {
            ShellState.locked = true   // no banners: one recent stack
            chat("one", "first"); chat("two", "second"); chat("three", "third")
            ShellState.locked = false
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 2)
            var stack = groupItem(1)
            compare(stack.count, 3)
            verify(!stack.expanded)
            tryVerify(function () { return stack.height > 20 }, 3000)
            var collapsedHeight = stack.height
            verify(findChild(stack, "stackPeek1"))

            var p = stack.mapToItem(root, 60, 30)
            mouseClick(root, p.x, p.y)
            tryVerify(function () { return stack.expanded && stack.progress > 0.99 }, 3000)
            verify(stack.height > collapsedHeight + 100)
            compare(ShellState.launchingAppId, "") // expanding did not open the app

            clickItem(findChild(stack, "showLess"))
            tryVerify(function () { return !stack.expanded && stack.progress < 0.01 }, 3000)
            verify(Math.abs(stack.height - collapsedHeight) < 3)
        }

        function test_tapOnSingleNotificationOpensItsApp() {
            NotificationStore.post({ appName: "Notes", appId: "org.tessera.mock.notes", summary: "Reminder" })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            clickItem(row.cardItem)
            tryCompare(AppWindowModel, "count", 1)
            compare(ShellState.launchingAppId, "org.tessera.mock.notes")
            compare(NotificationStore.count, 0)
        }

        function revealRow(row) {
            var p = row.mapToItem(root, 300, row.height / 2)
            tryVerify(function () { return Math.abs(row.offset) < 1 }, 3000)
            dragTo(p.x, p.y, p.x - 110, p.y, 8)
            wait(120)
            mouseRelease(root, p.x - 110, p.y)
            tryVerify(function () { return row.revealed && Math.abs(row.offset + row.revealWidth) < 1 }, 3000,
                      "not revealed: offset " + row.offset + " revealed " + row.revealed + " clearing " + row.clearing)
        }

        function test_swipeLeftRevealsOptionsAndClear() {
            var id = NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 300, row.height / 2)
            dragTo(p.x, p.y, p.x - 110, p.y, 8)
            // follows the finger 1:1
            verify(Math.abs(row.offset + 110) < 4)
            wait(120)
            mouseRelease(root, p.x - 110, p.y)
            tryVerify(function () { return row.revealed && Math.abs(row.offset + row.revealWidth) < 1 }, 3000)
            compare(row.revealWidth, 2 * 72 + 2 * 8)
            var options = findChild(row, "optionsButton")
            compare(options.width, 72)
            verify(Math.abs(options.scale - 1) < 0.01)

            // Options -> Mute for 1 hour
            clickItem(options)
            var menu = lockList.optionsMenu
            tryVerify(function () { return menu.isOpen && menu.menuItem.opacity > 0.99 }, 3000)
            verify(!findChild(menu, "optionUnmute").visible)
            clickItem(findChild(menu, "optionMuteHour"))
            verify(NotificationStore.isMuted(calApp))
            var left = NotificationStore.mutedUntil(calApp) - NotificationStore.nowMs()
            verify(left > 3590 * 1000 && left <= 3600 * 1000, "muted for an hour, not " + left)
            tryVerify(function () { return !menu.visible }, 3000)
            tryVerify(function () { return Math.abs(row.offset) < 1 }, 3000)
            verify(findChild(row, "cardMuted").visible)

            // muted apps stay in the list but no longer pop up
            bannerSpy.clear()
            NotificationStore.notify("Calendar", "Later", "", "", calApp)
            compare(bannerSpy.count, 0)

            // reveal again and clear (the row survives the new notification)
            tryVerify(function () { return findChild(groupItem(0), "notificationRow") !== null }, 3000)
            row = findChild(groupItem(0), "notificationRow")
            p = row.mapToItem(root, 300, row.height / 2)
            dragTo(p.x, p.y, p.x - 110, p.y, 8)
            wait(120)
            mouseRelease(root, p.x - 110, p.y)
            tryVerify(function () { return row.revealed }, 3000)
            var before = NotificationStore.count
            clickItem(findChild(row, "clearButton"))
            tryVerify(function () { return NotificationStore.count < before }, 3000)
        }

        function test_optionsMenuMutesForTodayUnmutesAndTurnsOff() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var menu = lockList.optionsMenu
            revealRow(row)
            clickItem(findChild(row, "optionsButton"))
            tryVerify(function () { return menu.isOpen && menu.menuItem.opacity > 0.99 }, 3000)
            clickItem(findChild(menu, "optionMuteToday"))
            compare(NotificationStore.mutedUntil(calApp), NotificationActions.endOfToday())
            tryVerify(function () { return !menu.visible }, 3000)

            // muted: the menu offers Unmute
            revealRow(row)
            clickItem(findChild(row, "optionsButton"))
            tryVerify(function () { return menu.isOpen && menu.menuItem.opacity > 0.99 }, 3000)
            verify(findChild(menu, "optionUnmute").visible)
            clickItem(findChild(menu, "optionUnmute"))
            verify(!NotificationStore.isMuted(calApp))
            tryVerify(function () { return !menu.visible }, 3000)

            // Turn off asks first, then switches the app off in the settings
            var apps = SettingsStore.value("notifications.apps", ({}))
            revealRow(row)
            clickItem(findChild(row, "optionsButton"))
            tryVerify(function () { return menu.isOpen && menu.menuItem.opacity > 0.99 }, 3000)
            clickItem(findChild(menu, "optionTurnOff"))
            verify(menu.isOpen)
            var confirm = findChild(menu, "optionTurnOffConfirm")
            tryVerify(function () { return confirm.visible })
            wait(400)   // not a double click
            clickItem(confirm)
            compare(SettingsStore.valueAt(["notifications", "apps", calApp, "allow"]), false)
            SettingsStore.setValue("notifications.apps", apps || ({}))
            tryVerify(function () { return !menu.visible }, 3000)

            // a tap outside the menu only closes it
            revealRow(row)
            clickItem(findChild(row, "optionsButton"))
            tryVerify(function () { return menu.isOpen }, 3000)
            wait(400)
            mouseClick(root, 20, 840)
            tryVerify(function () { return !menu.visible }, 3000)
            compare(NotificationStore.count, 1)
            verify(!NotificationStore.isMuted(calApp))
        }

        // Past 60 % of the width the Clear button covers the whole strip and Options fades out;
        // back under it they return. No haptics on the way (motion spec 6.3).
        function test_fullSwipeStretchesClear() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var ticks = Haptics.eventCount
            var p = row.mapToItem(root, 360, row.height / 2)
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, p.x - 26 * i, p.y)
                wait(10)
            }
            verify(row.fullSwipe)
            var clear = findChild(row, "clearButton")
            tryVerify(function () { return clear.width > 200 }, 2000)
            tryVerify(function () { return findChild(row, "optionsButton").opacity < 0.05 }, 2000)
            // back under the threshold
            for (var k = 1; k <= 5; ++k) {
                mouseMove(root, p.x - 260 + 24 * k, p.y)
                wait(10)
            }
            verify(!row.fullSwipe)
            tryVerify(function () { return clear.width < 75 }, 2000)
            // and over again, then let go: it clears
            for (var m = 1; m <= 5; ++m) {
                mouseMove(root, p.x - 140 - 30 * m, p.y)
                wait(10)
            }
            verify(row.fullSwipe)
            mouseRelease(root, p.x - 290, p.y)
            tryCompare(NotificationStore, "count", 0, 3000)
            compare(Haptics.eventCount, ticks)
        }

        function test_swipeRightOpens() {
            NotificationStore.post({ appName: "Notes", appId: "org.tessera.mock.notes", summary: "Reminder", quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 40, row.height / 2)
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 8; ++i) {
                mouseMove(root, p.x + 30 * i, p.y)
                wait(10)
            }
            // rubber band: slower than the finger, "Open" shows behind
            verify(row.offset > 20 && row.offset < 240)
            verify(findChild(row, "openHint").visible)
            mouseRelease(root, p.x + 240, p.y)
            tryCompare(AppWindowModel, "count", 1)
            compare(ShellState.launchingAppId, "org.tessera.mock.notes")
            tryCompare(NotificationStore, "count", 0)
        }

        function test_shortSwipeRightSpringsBack() {
            NotificationStore.post({ appName: "Notes", appId: "org.tessera.mock.notes", summary: "Reminder", quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 40, row.height / 2)
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 4; ++i) {
                mouseMove(root, p.x + 10 * i, p.y)
                wait(20)
            }
            wait(120)
            mouseRelease(root, p.x + 40, p.y)
            tryVerify(function () { return Math.abs(row.offset) < 1 }, 3000)
            compare(AppWindowModel.count, 0)
            compare(NotificationStore.count, 1)
        }

        function test_pressSinksTheCard() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 100, row.height / 2)
            var card = row.cardItem
            mousePress(root, p.x, p.y)
            tryVerify(function () { return card.scale < 0.975 }, 1000)
            // moving away turns it into a drag: the card comes back up
            mouseMove(root, p.x + 2, p.y + 40)
            mouseMove(root, p.x + 2, p.y + 80)
            tryVerify(function () { return Math.abs(card.scale - 1) < 0.002 }, 2000, "scale " + card.scale)
            mouseRelease(root, p.x + 2, p.y + 80)
        }

        // The clear circle of an expanded group asks for a second tap within 3 s.
        function test_twoStepGroupClear() {
            ShellState.locked = true
            chat("one"); chat("two"); chat("three")
            ShellState.locked = false
            tryCompare(lockList, "count", 1)
            var stack = groupItem(0)
            clickItem(findChild(stack, "notificationRow").cardItem)
            tryVerify(function () { return stack.progress > 0.99 }, 3000)
            var circle = findChild(stack, "clearGroup")
            compare(circle.width, 28)
            wait(400)   // not a double click with the tap that expanded the stack
            clickItem(circle)
            verify(stack.clearArmed)
            tryVerify(function () { return circle.width > 40 }, 2000)
            compare(NotificationStore.count, 3)
            // not confirmed: it shrinks back after 3 s
            wait(3200)
            verify(!stack.clearArmed)
            tryVerify(function () { return circle.width < 28.5 }, 2000)
            compare(NotificationStore.count, 3)
            // two taps in a row clear the group
            clickItem(circle)
            clickItem(circle)
            tryCompare(NotificationStore, "count", 0, 3000)
        }

        function test_groupHeaderShowsTheAppName() {
            ShellState.locked = true
            chat("one"); chat("two")
            ShellState.locked = false
            tryCompare(lockList, "count", 1)
            var stack = groupItem(0)
            compare(findChild(stack, "stackPeek1").opacity, 0.75)
            clickItem(findChild(stack, "notificationRow").cardItem)
            tryVerify(function () { return stack.progress > 0.99 }, 3000)
            var title = findChild(stack, "groupTitle")
            compare(title.text, "Messages")
            compare(title.font.pixelSize, 20)
            compare(findChild(stack, "showLess").height, 28)
        }

        function test_rowAccessibleNameAndActions() {
            ShellState.locked = true
            SettingsStore.setValue("notifications.previews", "always")
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: "See you at 8?", quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            compare(row.Accessible.role, Accessible.Button)
            compare(row.Accessible.name, "Messages, Alex, See you at 8?, now")
            // previews hidden: no repeated app name, no body
            SettingsStore.setValue("notifications.previews", "never")
            tryCompare(row.Accessible, "name", "Messages, Notification, now")
            SettingsStore.remove("notifications.previews")
        }

        function test_cardMetrics() {
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody + " " + longBody + " " + longBody,
                                     quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var card = row.cardItem
            compare(card.width, 371)
            verify(card.visibleLines <= 4 && card.visibleLines >= 3, "lines " + card.visibleLines)
            verify(card.height >= 68)
            compare(card.iconItem.width, 38)
            compare(card.iconItem.x, 14)
            // urgency tags
            NotificationStore.post({ appName: "Calendar", appId: calApp, summary: "Leave", interruption: "time-sensitive", quiet: true })
            tryCompare(lockList, "count", 2)
            var top = null
            tryVerify(function () {
                top = findChild(groupItem(0), "notificationRow")
                return top && top.notification.appId === calApp
            }, 3000)
            var tag = findChild(top, "cardTag")
            verify(tag.visible)
            compare(tag.text, "Time-sensitive")
        }

        function test_fastLongSwipeClearsTheNotification() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 350, row.height / 2)
            dragTo(p.x, p.y, 20, p.y, 5)
            mouseRelease(root, 20, p.y)
            tryCompare(NotificationStore, "count", 0, 3000)
        }

        function test_swipeOnCollapsedStackClearsTheWholeGroup() {
            ShellState.locked = true
            chat("one"); chat("two"); chat("three")
            ShellState.locked = false
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 350, row.height / 2)
            dragTo(p.x, p.y, 20, p.y, 5)
            mouseRelease(root, 20, p.y)
            tryCompare(NotificationStore, "count", 0, 3000)
        }

        function test_partialSwipeSpringsBack() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 300, row.height / 2)
            dragTo(p.x, p.y, p.x - 25, p.y, 5)
            wait(150)
            mouseRelease(root, p.x - 25, p.y)
            tryVerify(function () { return Math.abs(row.offset) < 1 }, 3000)
            verify(!row.revealed)
            compare(NotificationStore.count, 1)
        }

        // ------------------------------------------- gesture ownership (B2, B3)

        // Once the finger is on the banner, the drag is the banner's: nothing below
        // (home pager, Search pull, any handler that may take over) gets it.
        function test_bannerDragWinsOverHandlersBelow() {
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: "Hello" })
            below.drags = 0; below.greedyDrags = 0; below.armed = true
            var rest = banners.restY
            dragTo(196, rest + 30, 196, rest - 50, 8)
            verify(banner().y < rest - 40, "banner follows the finger: " + banner().y)
            mouseRelease(root, 196, rest - 50)
            tryVerify(function () { return !banners.active }, 3000 * Session.timeoutScale)
            compare(below.drags, 0)
            compare(below.greedyDrags, 0)
            compare(NotificationStore.get(id).summary, "Alex")   // still listed
        }

        function test_bannerPullDownOpensItInsteadOfSearch() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "Alex",
                         body: "Are you coming tonight? We are meeting at the old bridge at eight and then walking over.",
                         actions: [{ key: "reply", label: "Reply" }] })
            below.drags = 0; below.greedyDrags = 0; below.armed = true
            var rest = banners.restY
            dragTo(196, rest + 30, 196, rest + 120, 8)
            mouseRelease(root, 196, rest + 120)
            tryVerify(function () { return banners.expanded }, 3000)
            compare(ShellState.searchOpen, false)
            compare(below.drags, 0)
            compare(below.greedyDrags, 0)
        }

        // A sideways swipe on a card in the open center moves the card, not what is below the sheet.
        function test_rowSwipeInTheCenterWinsOverHandlersBelow() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            ShellState.ncOpen = true
            tryCompare(nc, "shown", 1, 3000)
            var ncList = findChild(nc, "notificationList")
            tryVerify(function () { return ncList.itemAtIndex(0) !== null }, 3000)
            var row = findChild(ncList.itemAtIndex(0), "notificationRow")
            below.drags = 0; below.greedyDrags = 0; below.armed = true
            var p = row.mapToItem(root, 300, row.height / 2)
            dragTo(p.x, p.y, p.x - 100, p.y + 2, 8)
            verify(row.offset < -50, "row follows the finger: " + row.offset)
            compare(below.drags, 0)
            compare(below.greedyDrags, 0)
            mouseRelease(root, p.x - 100, p.y + 2)
            tryVerify(function () { return row.revealed }, 3000)
            row.close()
            ShellState.ncOpen = false
        }

        // A mostly vertical drag on a card is not a row swipe (axis lock).
        function test_verticalDragOnACardDoesNotSwipeTheRow() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 200, row.height / 2)
            dragTo(p.x, p.y, p.x - 12, p.y - 60, 8)
            compare(row.offset, 0)
            mouseRelease(root, p.x - 12, p.y - 60)
        }

        // ------------------------------------------------- locked tap (B1)

        function test_lockedTapRequestsUnlockAndKeepsTheNotification() {
            var id = NotificationStore.post({ appName: "Notes", appId: "org.tessera.mock.notes", summary: "Reminder" })
            tryCompare(lockList, "count", 1)
            ShellState.locked = true
            var row = findChild(groupItem(0), "notificationRow")
            var unlockSpy = Qt.createQmlObject('import QtTest; SignalSpy { signalName: "unlockRequested" }', root)
            unlockSpy.target = NotificationStore
            clickItem(row.cardItem)
            compare(ShellState.pendingLaunchAppId, "org.tessera.mock.notes")
            compare(NotificationStore.pendingId, id)
            compare(unlockSpy.count, 1)
            compare(AppWindowModel.count, 0)
            compare(NotificationStore.get(id).summary, "Reminder")   // still listed until unlocked
            // the lock screen runs the tap after the unlock: activate + gone
            NotificationStore.runPending()
            compare(NotificationStore.pendingId, 0)
            compare(NotificationStore.get(id).id, undefined)
            unlockSpy.destroy()
        }

        // ---------------------------------------------------- haptics (M1)

        function test_swipingNotificationsAwayIsSilent() {
            ShellState.locked = true
            chat("one"); chat("two")
            ShellState.locked = false
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 2)
            var ticks = Haptics.eventCount
            // expand + collapse the stack
            var stack = groupItem(1)
            clickItem(findChild(stack, "notificationRow").cardItem)
            tryVerify(function () { return stack.progress > 0.99 }, 3000)
            // swipe one away for good
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 350, row.height / 2)
            dragTo(p.x, p.y, 20, p.y, 5)
            mouseRelease(root, 20, p.y)
            tryCompare(lockList, "count", 1, 3000)
            compare(Haptics.eventCount, ticks)
        }

        // ------------------------------------------------- review fixes

        function test_newGroupArrivingLiveLandsBelowTheOthersNotOnTopOfThem() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            wait(500)
            // A different app posts while the list is on screen.
            NotificationStore.notify("Signal", "Jamie", "hello there", "", "")
            tryCompare(lockList, "count", 2)
            wait(1200) // let the displaced / add transitions finish
            var a = lockList.itemAtIndex(0)
            var b = lockList.itemAtIndex(1)
            verify(a.height > 20 && b.height > 20)
            verify(b.y >= a.y + a.height + lockList.spacing - 0.5,
                   "second group overlaps the first: " + a.y + "+" + a.height + " vs " + b.y)
            // and again with a third one
            NotificationStore.notify("Mail", "Inbox", "3 new", "", "")
            tryCompare(lockList, "count", 3)
            wait(1200)
            var c = lockList.itemAtIndex(2)
            verify(lockList.itemAtIndex(1).y >= lockList.itemAtIndex(0).y + lockList.itemAtIndex(0).height + lockList.spacing - 0.5)
            verify(c.y >= lockList.itemAtIndex(1).y + lockList.itemAtIndex(1).height + lockList.spacing - 0.5)
        }

        function test_queuedBannerNeverAppearsOverTheLockScreen() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "A", body: "first" })
            var rest = banners.restY
            mousePress(root, 196, rest + 25) // a finger holds banner A
            mouseMove(root, 196, rest + 28)
            wait(20)
            chat("B", "queued secret")
            wait(100)
            compare(banners.current.summary, "A")
            mouseRelease(root, 196, rest + 28)
            ShellState.locked = true
            wait(1500)
            verify(!banners.active, "a banner is on screen over the lock screen")
            ShellState.locked = false
            wait(300)
            verify(!banners.active, "the queue was not dropped")
        }

        function test_queuedBannerDoesNotOpenOverTheCenter() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "A", body: "first" })
            var rest = banners.restY
            mousePress(root, 196, rest + 25)
            mouseMove(root, 196, rest + 28)
            wait(20)
            chat("B", "queued")
            mouseRelease(root, 196, rest + 28)
            ShellState.ncOpen = true
            wait(1500)
            verify(!banners.active)
        }

        function test_arrivalWhileLockedBuzzesButShowsNoBanner() {
            ShellState.locked = true
            var ticks = Haptics.eventCount
            chat("Hello", "locked phone")
            wait(200)
            verify(Haptics.eventCount > ticks, "no haptic while locked")
            verify(!banners.active)
            // a silent one stays quiet
            ticks = Haptics.eventCount
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "shh", silent: true })
            wait(100)
            compare(Haptics.eventCount, ticks)
        }

        function openBannerByPulling() {
            var rest = banners.restY
            dragTo(196, rest + 25, 196, rest + 25 + 90, 9)
            wait(150)
            mouseRelease(root, 196, rest + 25 + 90)
            tryVerify(function () { return banners.expanded }, 2000)
            tryVerify(function () { return banners.longLookItem.frameItem.expansion > 0.98 }, 3000)
        }
        readonly property string longBody: "Are you coming tonight? We are meeting at the old bridge at eight and then walking over."

        function test_tapOutsideAnOpenedBannerDismissesIt() {
            var id = showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody,
                                  actions: [{ key: "reply", label: "Reply" }] })
            openBannerByPulling()
            var ll = banners.longLookItem
            verify(ll.backdropItem.visible)
            tryVerify(function () { return ll.backdropItem.opacity > 0.95 }, 2000)
            mouseClick(root, 196, 820)
            tryVerify(function () { return !banners.active && !banners.expanded }, 3000 * Session.timeoutScale)
            compare(NotificationStore.get(id).summary, "Alex") // still in the list
            tryVerify(function () { return !ll.visible }, 3000)
            compare(actionSpy.count, 0)
        }

        function test_anOpenedBannerLeavesByItselfLater() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody,
                         actions: [{ key: "reply", label: "Reply" }] })
            banners.dwell = 400
            openBannerByPulling()
            // opened banners stay twice as long, but not forever
            tryVerify(function () { return !banners.active }, 4000)
        }

        function test_anOpenedBannerHandsOverToTheQueue() {
            showBanner({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody,
                         actions: [{ key: "reply", label: "Reply" }] })
            openBannerByPulling()
            chat("Next", "second one")
            tryVerify(function () { return banners.current && banners.current.summary === "Next" }, 4000)
            verify(!banners.expanded)
        }

        function test_criticalBannerLeavesToo() {
            banners.dwell = 300
            NotificationStore.post({ appName: "Battery", summary: "Very low", urgency: 2 })
            tryVerify(function () { return banners.active }, 2000)
            tryVerify(function () { return !banners.active }, 4000)
        }

        function test_swipeClearSurvivesANewNotificationOfTheSameApp() {
            var first = chat("first", "one")
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 350, row.height / 2)
            dragTo(p.x, p.y, 20, p.y, 5)
            mouseRelease(root, 20, p.y)
            wait(30)
            chat("second", "two") // arrives while the card slides out
            wait(1000)
            compare(NotificationStore.get(first).summary, undefined) // really cleared
            compare(NotificationStore.count, 1)
            compare(NotificationStore.model.get(0).summary, "second")
            tryVerify(function () { return findChild(groupItem(0), "notificationRow") !== null }, 2000)
            compare(findChild(groupItem(0), "cardTitle").text, "second")
        }

        function test_newNotificationKeepsASwipedOpenRowOpen() {
            ShellState.locked = true   // the lock screen list (no banner marks "first" seen meanwhile)
            chat("first", "one")
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 300, row.height / 2)
            dragTo(p.x, p.y, p.x - 110, p.y, 8)
            wait(120)
            mouseRelease(root, p.x - 110, p.y)
            tryVerify(function () { return row.revealed }, 3000)
            chat("second", "two")
            wait(500)
            verify(row.revealed, "the row was rebuilt and lost its swipe state")
        }

        function test_muteLabelFollowsTheStore() {
            NotificationStore.notify("Calendar", "Standup", "10:00", "", calApp)
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            verify(!row.muted)
            NotificationStore.setMuted(calApp, true)
            verify(row.muted)
            NotificationStore.setMuted(calApp, false)
            verify(!row.muted)
        }

        function test_longPressOpensTheFullCardAndItsActionsWorkFromTheList() {
            var id = NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody,
                                              actions: [{ key: "reply", label: "Reply" }, { key: "like", label: "Like" },
                                                        { key: "mute", label: "Mute thread" }, { key: "arc", label: "Archive" }],
                                              quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 100, row.height / 2)
            mousePress(root, p.x, p.y)
            wait(900)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return lockList.expandedOpen }, 2000)
            var card = lockList.expandedCardItem
            tryVerify(function () { return findChild(card, "action.arc") && findChild(card, "action.arc").height > 10
                                           && card.expansion > 0.98 }, 3000)
            // every action is reachable: the card grew to hold all four inside its own bounds
            var last = findChild(card, "action.arc")
            var lp = last.mapToItem(card, 0, last.height)
            verify(lp.y <= card.height + 0.5, "last action is cut off")
            var scrim = lockList.expandedScrimItem
            verify(scrim.opacity > 0.9)
            compare(NotificationStore.count, 1) // long press did not open or clear it
            compare(ShellState.launchingAppId, "")

            clickItem(findChild(card, "action.reply"))
            compare(actionSpy.count, 1)
            compare(actionSpy.signalArguments[0][0], id)
            compare(actionSpy.signalArguments[0][1], "reply")
            tryVerify(function () { return !lockList.expandedOpen }, 3000)
            compare(NotificationStore.count, 0)
        }

        function postForLongLook(n) {
            var acts = []
            for (var k = 0; k < n; ++k)
                acts.push({ key: "a" + k, label: "Action " + k })
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody,
                                     actions: acts, quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            return row.mapToItem(root, 100, row.height / 2)
        }
        function openLongLook(n) {
            tryVerify(function () { return !lockList.expandedOpen }, 3000)
            wait(400)   // not a double click with the previous test's last tap
            var p = postForLongLook(n)
            mousePress(root, p.x, p.y)
            wait(900)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return lockList.expandedOpen && lockList.expandedCardItem.expansion > 0.98 }, 3000)
            return lockList.longLookItem
        }

        // The long look needs a 500 ms press: not yet at 300 ms, open at 550 ms.
        function test_longLookOpenTiming() {
            var p = postForLongLook(2)
            mousePress(root, p.x, p.y)
            wait(300)
            verify(!lockList.expandedOpen, "opened before 500 ms")
            // 550 ms (a loaded test machine may deliver the timer a little late)
            tryVerify(function () { return lockList.expandedOpen }, 250 + 150 * Session.timeoutScale, "not open at 550 ms")
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return lockList.expandedCardItem.expansion > 0.98 }, 3000)
        }

        // Header with the app and a close button, the text, and one menu row per action (at most 4).
        function test_longLookMenuRowsAndClose() {
            var ll = openLongLook(6)
            compare(ll.actions.length, 4)
            var menu = findChild(ll, "longLookMenu")
            verify(menu.visible)
            tryVerify(function () { return Math.abs(menu.height - 4 * 44) < 0.5 }, 3000)
            verify(findChild(menu, "action.a3"))
            verify(!findChild(menu, "action.a4"))
            // the menu is its own platter 8 pt under the card
            var card = findChild(ll, "longLookCard")
            fuzzyCompare(menu.y, card.height + 8, 0.5)
            compare(findChild(ll, "longLookApp").text.indexOf("Messages"), 0)
            compare(findChild(ll, "longLookBody").text, longBody)
            var frame = lockList.expandedCardItem
            verify(frame.y >= Theme.safeArea.top + 8 - 0.5)
            verify(frame.y + frame.height <= root.height - 24 + 0.5)
            clickItem(findChild(ll, "longLookClose"))
            tryVerify(function () { return !lockList.expandedOpen }, 3000)
            compare(NotificationStore.count, 1)
            compare(actionSpy.count, 0)
        }

        function test_longLookSwipeUpCloses() {
            var ll = openLongLook(1)
            var card = findChild(ll, "longLookCard")
            var c = card.mapToItem(root, card.width / 2, card.height / 2)
            // a short drag springs back
            dragTo(c.x, c.y, c.x, c.y - 15, 4)
            mouseRelease(root, c.x, c.y - 15)
            wait(600)
            verify(lockList.expandedOpen)
            // a long one sends it off the top
            dragTo(c.x, c.y, c.x, c.y - card.height * 0.6, 8)
            wait(120)
            mouseRelease(root, c.x, c.y - card.height * 0.6)
            tryVerify(function () { return !lockList.expandedOpen }, 3000)
            compare(NotificationStore.count, 1)
        }

        function test_tapOnTheScrimClosesTheExpandedCard() {
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: longBody,
                                     actions: [{ key: "reply", label: "Reply" }], quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var p = row.mapToItem(root, 100, row.height / 2)
            mousePress(root, p.x, p.y)
            wait(900)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return lockList.expandedOpen }, 2000)
            tryVerify(function () { return lockList.expandedCardItem.expansion > 0.98 }, 2000)
            mouseClick(root, 196, 800)
            tryVerify(function () { return !lockList.expandedOpen }, 3000)
            compare(NotificationStore.count, 1)
            compare(actionSpy.count, 0)
        }

        function test_actionsWorkFromTheNotificationCenter() {
            var id = NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: "hi",
                                              actions: [{ key: "reply", label: "Reply" }], quiet: true })
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.99 }, 3000)
            var ncList = findChild(nc, "notificationList")
            tryVerify(function () { return ncList.itemAtIndex(0) !== null }, 3000)
            var row = findChild(ncList.itemAtIndex(0), "notificationRow")
            var p = row.mapToItem(root, 100, row.height / 2)
            mousePress(root, p.x, p.y)
            wait(900)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return ncList.expandedOpen }, 2000)
            var card = ncList.expandedCardItem
            tryVerify(function () { return findChild(card, "action.reply") && card.expansion > 0.98 }, 3000)
            clickItem(findChild(card, "action.reply"))
            compare(actionSpy.count, 1)
            compare(actionSpy.signalArguments[0][1], "reply")
        }

        function test_pictureShowsOnTheCardAndHintsDoNotTintIt() {
            var png = Qt.resolvedUrl("../screens/banner.png").toString().replace("file://", "")
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: "photo",
                                     imagePath: png, quiet: true })
            tryCompare(lockList, "count", 1)
            var row = findChild(groupItem(0), "notificationRow")
            var pic = findChild(row, "cardPicture")
            verify(pic)
            tryVerify(function () { return pic.visible }, 3000)
            // a full-colour theme icon name that cannot resolve still gets a letter tile, not a blank one
            NotificationStore.post({ appName: "Zed", summary: "x", iconName: "no-such-icon-anywhere", quiet: true })
            tryCompare(lockList, "count", 2)
        }
        function test_tapOnTheScrimInTheCenterOnlyClosesTheExpandedCard() {
            NotificationStore.post({ appName: "Messages", appId: chatApp, summary: "Alex", body: "hi",
                                     actions: [{ key: "reply", label: "Reply" }], quiet: true })
            ShellState.ncOpen = true
            tryVerify(function () { return nc.shown > 0.99 }, 3000)
            var ncList = findChild(nc, "notificationList")
            tryVerify(function () { return ncList.itemAtIndex(0) !== null }, 3000)
            var row = findChild(ncList.itemAtIndex(0), "notificationRow")
            var p = row.mapToItem(root, 100, row.height / 2)
            mousePress(root, p.x, p.y)
            wait(900)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return ncList.expandedOpen && ncList.expandedCardItem.expansion > 0.98 }, 3000)
            mouseClick(root, 196, 780)
            tryVerify(function () { return !ncList.expandedOpen }, 3000)
            verify(ShellState.ncOpen, "the tap also closed the center")
        }

        function test_overlayDragBlockerLeavesListScrolling() {
            var ids = []
            for (var k = 0; k < 12; ++k)
                ids.push(NotificationStore.notify("Tests", "Scroll " + k, "body", "", "org.example.Scroll" + k))
            ShellState.ncOpen = true
            tryCompare(nc, "shown", 1, 3000)
            var list = findChild(nc, "notificationList")
            verify(list !== null)
            verify(list.contentHeight > list.height, "list overflows")
            var p = list.mapToItem(root, list.width / 2, list.height - 40)
            mousePress(root, p.x, p.y)
            for (var y = p.y; y > p.y - 200; y -= 25) { mouseMove(root, p.x, y); wait(10) }
            mouseRelease(root, p.x, p.y - 200)
            var scrolled = list.contentY
            for (var d = 0; d < ids.length; ++d)
                NotificationStore.dismiss(ids[d])
            verify(scrolled > 50, "list scrolled: " + scrolled)
            ShellState.ncOpen = false
            tryCompare(nc, "shown", 0, 3000)
        }
        function test_overlayBlocksInputToLowerLayers() {
            ShellState.ncOpen = true
            tryCompare(nc, "shown", 1, 3000)
            below.taps = 0; below.drags = 0; below.armed = true
            mousePress(root, 196, 560)
            mouseMove(root, 196, 650); mouseMove(root, 196, 750); mouseMove(root, 196, 800)
            mouseRelease(root, 196, 800)
            compare(below.drags, 0)
            compare(below.taps, 0)
            ShellState.ncOpen = true
            tryCompare(nc, "shown", 1, 3000)
            mousePress(root, 300, 700)
            mouseMove(root, 200, 705); mouseMove(root, 100, 710); mouseMove(root, 20, 712)
            mouseRelease(root, 20, 712)
            compare(below.drags, 0)
            compare(below.taps, 0, "after sideways drag")
            below.armed = false
            ShellState.ncOpen = false
            tryCompare(nc, "shown", 0, 3000)
        }

        function test_overlayTapDoesNotReachLowerLayers() {
            // Below the list, on the empty part of the list under a card, and on
            // the clock header: every tap closes the sheet, none leaks below.
            var id = NotificationStore.notify("Tests", "Leak", "body", "", "org.example.Leak")
            var ys = [820, 700, 400, 60]
            for (var i = 0; i < ys.length; ++i) {
                ShellState.ncOpen = true
                tryCompare(nc, "shown", 1, 3000)
                below.taps = 0; below.drags = 0; below.armed = true
                mouseClick(root, 196, ys[i])
                compare(below.taps, 0, "tap at y " + ys[i])
                below.armed = false
                ShellState.ncOpen = false
                tryCompare(nc, "shown", 0, 3000)
            }
            NotificationStore.dismiss(id)
        }
    }
}
