// Page - one screen of a NavigationStack: a transparent navigation bar with floating buttons and
// a large title that is part of the content (it scrolls with it).
//
//   Page {
//       title: "Settings"
//       trailing: NavButton { iconName: "plus"; accessibleName: "Add" }
//       InsetGroupedList { anchors.fill: parent; ... }     // found automatically
//   }
//
// The first Flickable among the children (or `flickable`) gets topMargin = headerHeight so the
// content starts below the large title and scrolls underneath the bar. The large title moves 1:1
// with the content (and grows a little when pulled down); the inline title appears once it has
// gone under the bar. A scroll edge effect (soft fade, or a hard strip with `edgeEffect: "hard"`)
// keeps the bar legible over content. Without a Flickable the content area starts at `contentTop`.
//
// Safe area: in an edge-to-edge window the bar sits below the status bar (`safeTop`, the attached
// KitSafeArea.top: 0 inside a sheet); the page background and the edge effect reach the window
// top, and `headerHeight` / `contentTop` include the inset.
import QtQuick

Item {
    id: page
    property string title
    property string subtitle                 // second line of the inline title
    property bool largeTitle: true
    property string largeSubtitle            // line under the large title
    property color titleColor: KitTheme.label
    property Item titleContent: null         // custom centre item (replaces title / subtitle)
    property string backTitle: ""            // default: previous page title, else "Back"
    property string backButtonStyle: "minimal"   // "minimal" (chevron circle) | "titled"
    property bool showBackButton: true
    property bool backGesture: true          // false: no back swipe on this page
    property string edgeEffect: "soft"       // "soft" | "hard" | "none"
    property bool hidesTabBar: false         // inside a TabView: the tab bar slides away
    property string tabBarMinimize: "never"  // "never" | "onScrollDown"
    // Content kept clear at the bottom (flickable bottomMargin). Inside a TabView it defaults to
    // the floating tab bar's height (0 for pages that hide the bar).
    // With a toolbar: room for the toolbar plus 8 pt.
    property real bottomInset: hasToolbar ? toolbarBottom + KitTheme.bottomBarHeight + KitTheme.spacing.s
                                          : (_tabView && !hidesTabBar ? _tabView.barInset : 0)
    property Item _tabView: null
    // Bottom toolbar: items float at the bottom (48 pt surfaces, grouped like bar items). A
    // `BarSpacer { flexible: true }` splits them into a leading and a trailing group.
    //   toolbar: [ NavButton { iconName: "folder" }, BarSpacer { flexible: true }, NavButton { iconName: "pencil" } ]
    property alias toolbar: toolbarBox.data
    readonly property bool hasToolbar: _toolbarItems > 0
    // Distance of the toolbar's bottom edge from the page bottom: floatingInset, 8 above a tab
    // bar, 8 above the keyboard.
    readonly property real toolbarBottom: Qt.inputMethod.visible ? KitTheme.spacing.s
                                        : (_tabView && !hidesTabBar ? _tabView.barInset + KitTheme.spacing.s
                                                                    : KitTheme.floatingInset)
    property int _toolbarItems: 0
    // During a push/pop the toolbar cross-fades in place only when the other page has one too;
    // otherwise it slides with its page.
    readonly property bool _toolbarShared: {
        if (!stack || !stack.pages)
            return false
        const ps = stack.pages
        const i = ps.indexOf(page)
        if (i < 0)
            return false
        const n = i === ps.length - 1 ? ps[i - 1] : ps[i + 1]
        return n !== undefined && n !== null && n.hasToolbar === true
    }
    property Flickable flickable: null
    property color backgroundColor: KitTheme.bg("grouped", page.Elevation.elevated)
    // Set by NavigationStack; null when the page is used on its own.
    property var stack: null
    default property alias content: body.data
    property alias leading: leadingBox.data
    property alias trailing: trailingBox.data

    // Top safe-area inset (status bar) above the bar.
    readonly property real safeTop: page.KitSafeArea.top
    readonly property real largeHeaderHeight: largeTitle ? KitTheme.largeTitleHeight
                                                           + (largeSubtitle !== "" ? KitTheme.largeSubtitleHeight : 0) : 0
    // Bottom of the navigation bar (safe area + bar).
    readonly property real barBottom: safeTop + KitTheme.navBarHeight
    readonly property real headerHeight: barBottom + largeHeaderHeight + _headerExtra
    readonly property real contentTop: headerHeight
    // Scroll distance from rest (0) downwards; negative while overscrolled at the top.
    readonly property real scrollOffset: flickable ? flickable.contentY - flickable.originY + headerHeight : 0
    // 0 = large title fully shown, 1 = collapsed under the bar.
    readonly property real collapse: largeTitle ? KitMotion.clamp(scrollOffset / (KitTheme.largeTitleHeight * 0.85), 0, 1) : 1
    readonly property bool canGoBack: showBackButton && stack !== null && stack !== undefined && stack.depth > 1
                                      && (stack.pages === undefined || stack.pages.indexOf(page) > 0)
    readonly property string effectiveBackTitle: backTitle !== "" ? backTitle : (stack && stack.previousTitle ? (stack.previousTitle(page) || "Back") : "Back")
    // Inline title state (threshold with hysteresis); true from the start without a large title.
    readonly property bool inlineTitleShown: !largeTitle || _inlineShown
    // How much content is under the bar (0..1): drives the top edge effect.
    readonly property real edgeEffectOpacity: edgeEffect === "none" ? 0 : KitMotion.clamp(scrollOffset / 12, 0, 1)

    // Extra header height below the large title (stacked search field); content inset added by
    // PullToRefresh while it holds the list open.
    property real _headerExtra: 0
    property real _refreshHold: 0
    readonly property bool _kitPage: true

    // Bar cross-fade, set by NavigationStack during transitions (1 = settled).
    property real _barOpacity: 1
    property real _titleShift: 0
    property real _backOpacity: 1
    property real _backScale: 1
    property real _transition: 1

    property bool _inlineShown: false
    onScrollOffsetChanged: _updateInline()
    onLargeTitleChanged: _updateInline()
    function _updateInline() {
        if (!largeTitle)
            return
        const extra = largeSubtitle !== "" ? KitTheme.largeSubtitleHeight : 0
        if (!_inlineShown && scrollOffset >= 40 + extra)
            _inlineShown = true
        else if (_inlineShown && scrollOffset < 34 + extra)
            _inlineShown = false
    }

    function _detect() {
        if (flickable)
            return
        for (let i = 0; i < body.children.length; ++i) {
            const c = body.children[i]
            if (c.contentY !== undefined && c.topMargin !== undefined && c.flickableDirection !== undefined) {
                flickable = c
                return
            }
        }
    }
    // Back to the rest position. animated: spring (0.5, 1.0) on contentY.
    function scrollToTop(animated) {
        if (!flickable)
            return
        const target = flickable.originY - flickable.topMargin
        if (animated === true) {
            flickable.cancelFlick()
            topScroll.snapTo(flickable.contentY)
            topScroll.animateTo(target, 0)
        } else {
            topScroll.stop()
            flickable.contentY = target
        }
    }
    KitSpring {
        id: topScroll
        response: 0.5
        dampingFraction: 1.0
        epsilon: 0.5
        onValueChanged: if (running && page.flickable) page.flickable.contentY = value
    }
    Connections {
        target: page.flickable
        function onDraggingChanged() { if (page.flickable.dragging) topScroll.stop() }
    }

    Component.onCompleted: {
        for (let p = parent; p; p = p.parent)
            if (p._kitTabView === true) { _tabView = p; break }
        _detect()
        if (flickable) {
            scrollToTop()                 // before the first frame: no visible jump
            settleTimer.start()           // again once list delegates have settled originY
        }
        _layoutBar()
        inlineSpring.snapTo(inlineTitleShown ? 1 : 0)
    }
    Component.onDestruction: {
        topScroll.stop()
        _unhookBar()
    }

    Rectangle {
        anchors.fill: parent
        color: page.backgroundColor
    }
    Item {
        id: body
        anchors.fill: parent
    }
    Binding {
        target: page.flickable
        property: "bottomMargin"
        value: page.bottomInset
        when: page.flickable !== null && page.bottomInset > 0
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: page.flickable
        property: "topMargin"
        value: page.headerHeight + page._refreshHold
        when: page.flickable !== null
        restoreMode: Binding.RestoreNone
    }

    // ---------------------------------------------------------------- large title (content)
    Item {
        id: titleLayer
        anchors.fill: parent
        clip: true            // never draw above the window top while scrolled away
        z: 5
        Item {
            id: largeTitleBox
            objectName: "largeTitle"
            visible: page.largeTitle
            y: page.barBottom - page.scrollOffset
            width: parent.width
            height: page.largeHeaderHeight
            KitText {
                id: largeTitleText
                x: KitTheme.margin
                y: (KitTheme.largeTitleHeight - height) / 2 - 1.5
                width: parent.width - 2 * KitTheme.margin
                text: page.title
                font: KitTheme.largeTitle
                color: page.titleColor
                transformOrigin: Item.Left
                scale: 1 + 0.12 * KitMotion.clamp(-page.scrollOffset / 400, 0, 1)
                Accessible.role: Accessible.Heading
                Accessible.ignored: page.inlineTitleShown
            }
            KitText {
                objectName: "largeSubtitle"
                visible: page.largeSubtitle !== ""
                x: KitTheme.margin
                y: KitTheme.largeTitleHeight - 4
                width: parent.width - 2 * KitTheme.margin
                text: page.largeSubtitle
                font: KitTheme.subheadline
                color: KitTheme.secondaryLabel
            }
        }
    }

    // ---------------------------------------------------------------- scroll edge effect
    Item {
        id: edge
        objectName: "navBarBackground"
        z: 8
        width: parent.width
        // From the window top (under the status bar) to past the bar.
        height: page.barBottom + KitTheme.edgeFadeExtent
        opacity: page.edgeEffectOpacity
        visible: opacity > 0
        Rectangle {
            // Soft: the page background fading out below the bar.
            visible: page.edgeEffect === "soft"
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.alpha(page.backgroundColor, 0.98) }
                GradientStop { position: 0.5; color: Qt.alpha(page.backgroundColor, 0.94) }
                GradientStop { position: 0.75; color: Qt.alpha(page.backgroundColor, 0.6) }
                GradientStop { position: 1.0; color: Qt.alpha(page.backgroundColor, 0.0) }
            }
        }
        Rectangle {
            // Hard: an opaque chrome strip with a hairline.
            visible: page.edgeEffect === "hard"
            width: parent.width
            height: page.barBottom
            color: KitTheme.chromeFill
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: KitTheme.hairline
                color: KitTheme.separator
            }
        }
    }

    // ---------------------------------------------------------------- bar
    // The bar does not slide with the page: it is held in place (x = -page.x) and cross-fades
    // with the transition progress the stack hands in (_barOpacity, _titleShift).
    Item {
        id: bar
        objectName: "navBar"
        x: page.stack ? -page.x : 0
        y: page.safeTop
        width: parent.width
        height: KitTheme.navBarHeight
        z: 10
        readonly property real edgeEffectOpacity: page.edgeEffectOpacity

        Item {
            id: backButton
            objectName: "navBack"
            x: KitTheme.barMargin
            width: page.backButtonStyle === "titled"
                   ? Math.min(120, backRow.implicitWidth + 24) : KitTheme.barButtonSize
            height: KitTheme.barButtonSize
            visible: page.canGoBack
            opacity: page._backOpacity
            scale: page._backScale
            readonly property bool pressed: backArea.pressed
            Accessible.role: Accessible.Button
            Accessible.name: page.effectiveBackTitle !== "" ? "Back, " + page.effectiveBackTitle : "Back"
            Accessible.onPressAction: page._goBack()
            KitSurface {
                anchors.fill: parent
                pressed: backButton.pressed
            }
            Row {
                id: backRow
                anchors.centerIn: parent
                spacing: 2
                KitIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-left"
                    size: 20
                    strokeWidth: 2.4
                    color: KitTheme.label
                }
                KitText {
                    visible: page.backButtonStyle === "titled"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 120 - 24 - 22)
                    text: page.effectiveBackTitle
                    color: KitTheme.label
                }
            }
            MouseArea {
                id: backArea
                anchors.fill: parent
                onClicked: page._goBack()
                onDoubleClicked: page._goBack()
                onPressAndHold: page._backMenu()
            }
        }

        // Leading items: after the back button (gap 8) or at the bar margin.
        Item {
            id: leadingSurfaces
            x: leadingBox.x
            opacity: page._barOpacity
            Repeater {
                model: page._leadingGroups
                delegate: KitSurface {
                    required property var modelData
                    x: modelData.x
                    width: modelData.w
                    height: KitTheme.barButtonSize
                    prominent: modelData.prominent
                    tint: modelData.tint
                    pressed: modelData.single !== null && modelData.single.pressed === true
                }
            }
        }
        Item {
            id: leadingBox
            x: backButton.visible ? backButton.x + backButton.width + KitTheme.barGroupSpacing : KitTheme.barMargin
            height: KitTheme.navBarHeight
            width: page._leadingWidth
            opacity: page._barOpacity
            onChildrenChanged: page._hookBar()
        }

        Item {
            id: trailingSurfaces
            x: trailingBox.x
            opacity: page._barOpacity
            Repeater {
                model: page._trailingGroups
                delegate: KitSurface {
                    required property var modelData
                    x: modelData.x
                    width: modelData.w
                    height: KitTheme.barButtonSize
                    prominent: modelData.prominent
                    tint: modelData.tint
                    pressed: modelData.single !== null && modelData.single.pressed === true
                }
            }
        }
        Item {
            id: trailingBox
            x: bar.width - KitTheme.barMargin - width
            height: KitTheme.navBarHeight
            width: page._trailingWidth
            opacity: page._barOpacity
            onChildrenChanged: page._hookBar()
        }

        // Inline title (+ subtitle): centred on the window, shifted toward the roomier side
        // when the bar items leave no centred slot; elided.
        Item {
            id: titleBox
            readonly property real lo: (backButton.visible || leadingBox.width > 0
                                        ? Math.max(backButton.visible ? backButton.x + backButton.width : 0,
                                                   leadingBox.width > 0 ? leadingBox.x + leadingBox.width : 0)
                                        : 0) + KitTheme.barGroupSpacing
            readonly property real hi: (trailingBox.width > 0 ? trailingBox.x : bar.width) - KitTheme.barGroupSpacing
            readonly property real room: Math.max(0, hi - lo)
            readonly property real want: page.titleContent ? page.titleContent.implicitWidth
                                                            : Math.max(inlineTitle.implicitWidth, inlineSub.visible ? inlineSub.implicitWidth : 0)
            width: Math.min(want, room)
            height: KitTheme.navBarHeight
            x: KitMotion.clamp((bar.width - width) / 2, lo, Math.max(lo, hi - width)) + page._titleShift
            opacity: page._barOpacity

            KitText {
                id: inlineTitle
                objectName: "inlineTitle"
                visible: page.titleContent === null
                width: parent.width
                y: (inlineSub.visible ? (KitTheme.navBarHeight - 35) / 2 : (KitTheme.navBarHeight - height) / 2)
                   + 4 * (1 - inlineSpring.value)
                horizontalAlignment: Text.AlignHCenter
                text: page.title
                font: KitTheme.inlineTitle            // headline, capped like bar buttons
                color: KitTheme.label
                opacity: inlineSpring.value
                Accessible.role: Accessible.Heading
                Accessible.ignored: !page.inlineTitleShown
            }
            KitText {
                id: inlineSub
                objectName: "inlineSubtitle"
                visible: page.subtitle !== "" && page.titleContent === null
                width: parent.width
                y: inlineTitle.y + 20
                horizontalAlignment: Text.AlignHCenter
                text: page.subtitle
                font: KitTheme.textStyle("caption1", { maxStep: KitTheme.chromeMaxStep }).font
                color: KitTheme.secondaryLabel
                opacity: inlineSpring.value
            }
            KitSpring {
                id: inlineSpring
                response: 0.25
                dampingFraction: 1.0
                epsilon: 0.0005
            }
            Connections {
                target: page
                function onInlineTitleShownChanged() { inlineSpring.animateTo(page.inlineTitleShown ? 1 : 0, 0) }
            }
        }
    }
    onTitleContentChanged: {
        if (titleContent) {
            titleContent.parent = titleBox
            titleContent.anchors.centerIn = titleBox
        }
    }

    function _goBack() {
        if (page.stack)
            page.stack.pop()
    }
    // Long press on the back button: the pages below, nearest first.
    function _backMenu() {
        if (!stack || !stack.pages)
            return
        const i = stack.pages.indexOf(page)
        if (i < 1)
            return
        const rows = []
        _menuPages = []
        for (let k = i - 1; k >= 0; --k) {
            const t = stack.pages[k].title
            rows.push({ text: t !== "" ? t : "Untitled" })
            _menuPages.push(stack.pages[k])
        }
        backMenuLoader.active = true
        const m = backMenuLoader.item
        m.popupFrom(backButton, backButton.width / 2, backButton.height, rows)
    }
    property var _menuPages: []
    Loader {
        id: backMenuLoader
        objectName: "backMenuLoader"
        active: false
        anchors.fill: parent
        sourceComponent: ContextMenu {
            objectName: "backMenu"
            anchors.fill: parent
            onTriggered: (i) => {
                const target = page._menuPages[i]
                if (target && page.stack)
                    page.stack.popTo(target)
            }
        }
    }

    // ------------------------------------------------------------ bottom toolbar
    Rectangle {
        // Soft bottom edge effect behind the toolbar while content continues below it.
        objectName: "toolbarEdge"
        visible: page.hasToolbar && page.edgeEffect !== "none"
        z: 9
        width: page.width
        height: page.toolbarBottom + KitTheme.bottomBarHeight + KitTheme.edgeFadeExtent
        y: page.height - height
        opacity: {
            const f = page.flickable
            // Hidden (no toolbar): do not follow contentY, every scroll frame would re-run this.
            if (!f || !visible)
                return 1
            const maxY = f.contentHeight + f.bottomMargin - f.height + f.originY
            return KitMotion.clamp((maxY - f.contentY) / 12, 0, 1)
        }
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(page.backgroundColor.r, page.backgroundColor.g, page.backgroundColor.b, 0) }
            GradientStop { position: 0.6; color: Qt.rgba(page.backgroundColor.r, page.backgroundColor.g, page.backgroundColor.b, 0.85) }
            GradientStop { position: 1; color: page.backgroundColor }
        }
    }
    Item {
        id: toolbarLayer
        objectName: "toolbar"
        z: 10
        x: page._toolbarShared ? -page.x : 0
        y: page.height - page.toolbarBottom - KitTheme.bottomBarHeight
        width: page.width
        height: KitTheme.bottomBarHeight
        opacity: page._toolbarShared ? page._barOpacity : 1
        Repeater {
            model: page._toolbarGroups
            delegate: KitSurface {
                required property var modelData
                x: modelData.x
                width: modelData.w
                height: KitTheme.bottomBarHeight
                prominent: modelData.prominent
                tint: modelData.tint
                pressed: modelData.single !== null && modelData.single.pressed === true
            }
        }
        Item {
            id: toolbarBox
            width: parent.width
            height: parent.height
            onChildrenChanged: page._hookBar()
            onWidthChanged: page._queueBar()
        }
    }
    property var _toolbarGroups: []

    // Lays the toolbar out: items before a flexible BarSpacer from the leading inset, the rest
    // ending at the trailing inset.
    function _layoutToolbar() {
        const kids = toolbarBox.children
        const lead = []
        const trail = []
        let split = false
        let n = 0
        for (let i = 0; i < kids.length; ++i) {
            const k = kids[i]
            if (k._barSpacer === true && k.flexible === true) {
                split = true
                continue
            }
            if (k._barSpacer !== true && k.visible)
                n++
            ;(split ? trail : lead).push(k)
        }
        const h = KitTheme.bottomBarHeight
        const l = _layoutGroups({ children: lead, height: h }, h)
        const t = _layoutGroups({ children: trail, height: h }, h)
        const inset = KitTheme.floatingInset
        const tx = toolbarBox.width - inset - t.width
        for (let i = 0; i < lead.length; ++i)
            lead[i].x += inset
        for (let i = 0; i < trail.length; ++i)
            trail[i].x += tx
        const groups = []
        for (let g = 0; g < l.groups.length; ++g) {
            const o = l.groups[g]
            o.x += inset
            groups.push(o)
        }
        for (let g = 0; g < t.groups.length; ++g) {
            const o = t.groups[g]
            o.x += tx
            groups.push(o)
        }
        _toolbarGroups = groups
        _toolbarItems = n
    }

    // ------------------------------------------------------------ bar item grouping
    property var _leadingGroups: []
    property var _trailingGroups: []
    property real _leadingWidth: 0
    property real _trailingWidth: 0
    property var _hooked: []
    property bool _layoutQueued: false

    function _hookBar() {
        const boxes = [leadingBox, trailingBox, toolbarBox]
        for (let b = 0; b < boxes.length; ++b) {
            const kids = boxes[b].children
            for (let i = 0; i < kids.length; ++i) {
                const k = kids[i]
                if (_hooked.indexOf(k) >= 0)
                    continue
                _hooked.push(k)
                if (k._inBar !== undefined)
                    k._inBar = true
                if (boxes[b] === toolbarBox && k._barHeight !== undefined)
                    k._barHeight = KitTheme.bottomBarHeight
                k.visibleChanged.connect(page._queueBar)
                k.implicitWidthChanged.connect(page._queueBar)
                if (k.textChanged)
                    k.textChanged.connect(page._queueBar)
                if (k.iconNameChanged)
                    k.iconNameChanged.connect(page._queueBar)
            }
        }
        _queueBar()
    }
    function _unhookBar() {
        for (let i = 0; i < _hooked.length; ++i) {
            const k = _hooked[i]
            try {
                k.visibleChanged.disconnect(page._queueBar)
                k.implicitWidthChanged.disconnect(page._queueBar)
                if (k.textChanged)
                    k.textChanged.disconnect(page._queueBar)
                if (k.iconNameChanged)
                    k.iconNameChanged.disconnect(page._queueBar)
            } catch (e) {
                // already gone
            }
        }
        _hooked = []
    }
    function _queueBar() {
        if (_layoutQueued)
            return
        _layoutQueued = true
        barTimer.start()
    }
    Timer {
        id: settleTimer
        interval: 0
        onTriggered: if (page.flickable && !page.flickable.moving) page.scrollToTop()
    }
    Timer {
        // Coalesces bar re-layouts; dies with the page (unlike Qt.callLater).
        id: barTimer
        interval: 0
        onTriggered: page._layoutBar()
    }
    // Lays out one bar box; returns { width, groups } (groups = surfaces behind the items).
    function _layoutGroups(box, height) {
        const kids = box.children
        const groups = []
        let cur = null
        let x = 0
        let first = true
        for (let i = 0; i < kids.length; ++i) {
            const k = kids[i]
            if (k._barSpacer === true) {
                cur = null
                continue
            }
            if (!k.visible)
                continue
            const kit = k._kitBarItem === true
            const icon = kit && k.iconOnly === true && !k.prominent
            const w = k.implicitWidth > 0 ? k.implicitWidth : k.width
            if (!(cur && cur.icon && icon)) {
                if (!first)
                    x += KitTheme.barGroupSpacing
                cur = { x: x, w: 0, icon: icon, surface: kit, prominent: kit && k.prominent === true,
                        tint: kit && k.destructive ? KitTheme.red : KitTheme.accent, items: [] }
                groups.push(cur)
            }
            first = false
            k.x = x
            k.y = (box.height - (k.implicitHeight > 0 ? k.implicitHeight : k.height)) / 2
            if (k.implicitWidth > 0)
                k.width = w
            x += w
            cur.w += w
            cur.items.push(k)
            if (!icon)
                cur = null         // text and prominent buttons stand alone
        }
        const surfaces = []
        for (let g = 0; g < groups.length; ++g) {
            if (groups[g].surface)
                surfaces.push({ x: groups[g].x, w: groups[g].w, prominent: groups[g].prominent, tint: groups[g].tint,
                                single: groups[g].items.length === 1 ? groups[g].items[0] : null })
        }
        return { width: x, groups: surfaces }
    }
    function _layoutBar() {
        _layoutQueued = false
        const l = _layoutGroups(leadingBox, KitTheme.barButtonSize)
        const t = _layoutGroups(trailingBox, KitTheme.barButtonSize)
        _leadingWidth = l.width
        _trailingWidth = t.width
        _leadingGroups = l.groups
        _trailingGroups = t.groups
        _layoutToolbar()
    }
}
