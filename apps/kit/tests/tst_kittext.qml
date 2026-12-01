import QtQuick
import QtTest
import Tessera.Kit

// Foundations spec 3 (typography), 4 (colour) and 6 (shape) in the Kit: the text-size table,
// Bold Text, leading, components without literal font sizes, accessibility stacking.
TestCase {
    id: tc
    name: "KitText"
    width: 393
    height: 807
    visible: true
    when: windowShown

    function init() {
        KitSettings.clearOverrides()
        KitSettings.darkOverride = -1
    }
    function cleanupTestCase() {
        KitSettings.clearOverrides()
        KitSettings.darkOverride = -1
    }

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function setText(step, bold) {
        KitSettings.setOverride("accessibility.largerText", step > 6)
        KitSettings.setOverride("display.textSize", step)
        KitSettings.setOverride("accessibility.boldText", bold === true)
    }

    Component { id: textComp; KitText { text: "Hello" } }

    function test_textStyleSetsFixedLeading() {
        const t = createTemporaryObject(textComp, tc, { textStyle: "body" })
        compare(KitTheme.textStep, 3)
        compare(t.font.pixelSize, 17)
        compare(t.lineHeightMode, Text.FixedHeight)
        compare(t.lineHeight, 22)
        compare(t.implicitHeight, 22)
        t.textStyle = "footnote"
        compare(t.font.pixelSize, 13)
        compare(t.implicitHeight, 18)
        // Legacy callers that set a font keep its natural line pitch.
        const legacy = createTemporaryObject(textComp, tc, { font: KitTheme.title2 })
        compare(legacy.lineHeightMode, Text.ProportionalHeight)
    }

    function test_tableFloorAndAccessibilitySteps() {
        setText(0)
        compare(KitTheme.caption2.pixelSize, 11)
        compare(KitTheme.caption1.pixelSize, 11)
        compare(KitTheme.body.pixelSize, 14)
        setText(11)                       // AX5 needs "Larger accessibility sizes"
        compare(KitTheme.textStep, 11)
        verify(KitTheme.isAccessibilitySize)
        compare(KitTheme.body.pixelSize, 53)
        compare(KitTheme.leading.body, 62)
        compare(KitTheme.largeTitle.pixelSize, 60)
        compare(KitTheme.caption2.pixelSize, 40)
        KitSettings.setOverride("accessibility.largerText", false)
        compare(KitTheme.textStep, 6)     // clamped
        compare(KitTheme.body.pixelSize, 23)
        compare(KitTheme.scaled(22), 22 * 23 / 17)
    }

    // Bold Text raises every weight one step (3.7).
    function test_boldTextStepsEveryWeightUp() {
        compare(KitTheme.headline.weight, Font.DemiBold)
        compare(KitTheme.largeTitle.weight, Font.Bold)
        compare(KitTheme.body.weight, Font.Normal)
        setText(3, true)
        compare(KitTheme.body.weight, Font.DemiBold)
        compare(KitTheme.headline.weight, Font.Bold)
        compare(KitTheme.largeTitle.weight, Font.ExtraBold)
        compare(KitTheme.caption1.weight, Font.DemiBold)
        compare(KitTheme.weight(Font.Medium), Font.Bold)
        compare(KitTheme.weight(Font.ExtraBold), Font.Black)
        compare(KitTheme.fixed.tabBarLabel.weight, Font.Bold)
        compare(KitTheme.fixed.tabBarLabel.pixelSize, 10)
    }

    // Inter tracking curve from the final size (3.3).
    function test_trackingFollowsTheCurve() {
        verify(Math.abs(KitTheme.tracking(17) - (-0.22)) < 0.01)
        verify(Math.abs(KitTheme.tracking(34) - (-0.74)) < 0.02)
        verify(Math.abs(KitTheme.tracking(11) - 0.05) < 0.01)
        verify(Math.abs(KitTheme.body.letterSpacing - (-0.22)) < 0.03)   // QFont stores 1/64 px
        setText(11)
        verify(Math.abs(KitTheme.footnote.letterSpacing - KitTheme.tracking(44, KitTheme.footnote.family !== KitTheme.fontFamily)) < 0.03)
    }

    // Colour set (4.2-4.7): appearance x increase contrast.
    function test_semanticColoursFollowAppearanceAndContrast() {
        KitSettings.darkOverride = 0
        verify(Qt.colorEqual(KitTheme.blue, Qt.rgba(0, 136 / 255, 1, 1)))
        compare(Math.round(KitTheme.secondaryLabel.a * 100), 60)
        KitSettings.setOverride("accessibility.increaseContrast", true)
        verify(Qt.colorEqual(KitTheme.blue, Qt.rgba(30 / 255, 110 / 255, 244 / 255, 1)))
        compare(Math.round(KitTheme.secondaryLabel.a * 100), 76)
        compare(Math.round(KitTheme.fill.a * 100), 30)
        verify(Qt.colorEqual(KitTheme.secondaryBackground, Qt.rgba(235 / 255, 235 / 255, 240 / 255, 1)))
        KitSettings.darkOverride = 1
        verify(Qt.colorEqual(KitTheme.blue, Qt.rgba(92 / 255, 184 / 255, 1, 1)))
        verify(Qt.colorEqual(KitTheme.bg("background", true), Qt.rgba(36 / 255, 36 / 255, 38 / 255, 1)))
        KitSettings.setOverride("accessibility.increaseContrast", false)
        verify(Qt.colorEqual(KitTheme.bg("secondaryGrouped", true), Qt.rgba(44 / 255, 44 / 255, 46 / 255, 1)))
        verify(Qt.colorEqual(KitTheme.bg("secondaryGrouped", false), Qt.rgba(28 / 255, 28 / 255, 30 / 255, 1)))
        verify(Qt.colorEqual(KitTheme.accent, KitTheme.blue))
        compare(KitTheme.foregroundOn(KitTheme.yellow), "#000000")
        KitSettings.darkOverride = 0
        verify(Qt.colorEqual(KitTheme.foregroundOn(KitTheme.blue), "#ffffff"))
    }

    function test_shapeTokens() {
        compare(KitTheme.radius.concentric(36, 8, 12), 28)
        compare(KitTheme.radius.concentric(20, 16, 6), 6)
        compare(KitTheme.radius.capsule(32), 16)
        compare(KitTheme.safeBottom, 34)
        // One physical pixel.
        compare(KitTheme.hairline * Screen.devicePixelRatio, 1)
    }

    // ------------------------------------------------------------------ components (F-4)
    Component { id: navButtonComp; NavButton { text: "Components" } }
    Component {
        id: alertComp
        Item {
            width: 393
            height: 807
            property alias alert: alert
            Alert {
                id: alert
                anchors.fill: parent
                title: "Empty trash?"
                message: "This cannot be undone."
                actions: [{ text: "Cancel" }, { text: "Empty", destructive: true, bold: true }]
            }
        }
    }

    // Bar buttons follow the text size up to xxxLarge and Bold Text (13.4 #2).
    function test_navButtonFollowsTextSizeAndBold() {
        const b = createTemporaryObject(navButtonComp, tc)
        const label = find(b, "navButtonLabel")
        compare(label.font.pixelSize, 17)
        setText(6, true)
        compare(label.font.pixelSize, 23)
        compare(label.font.weight, Font.DemiBold)
        setText(10, false)
        compare(label.font.pixelSize, 23)   // capped at xxxLarge
        b.bold = true
        compare(label.font.weight, Font.DemiBold)
    }

    function test_alertButtonsFollowBody() {
        setText(6, true)
        const h = createTemporaryObject(alertComp, tc)
        h.alert.present()
        wait(400)
        const labels = []
        for (let i = 0; i < 2; ++i)
            labels.push(find(find(h.alert, "alertAction" + i), "alertActionLabel"))
        compare(labels[0].font.pixelSize, KitTheme.body.pixelSize)
        compare(labels[0].font.pixelSize, 23)
        // Capsule buttons: Medium labels (Semibold for the primary action; a destructive action is
        // never primary), one step heavier with Bold Text.
        compare(labels[0].font.weight, KitTheme.weight(Font.Medium))
        compare(labels[0].font.weight, Font.Bold)         // Medium + Bold Text
        compare(labels[1].font.weight, Font.Bold)         // destructive, not primary: Medium + Bold Text
        compare(find(h.alert, "alertTitle").font.pixelSize, 23)
        // Side by side at xxxLarge, stacked at accessibility sizes.
        verify(!h.alert.stacked)
        setText(9)
        verify(h.alert.stacked)
        wait(50)
        const a0 = find(h.alert, "alertAction0")
        const a1 = find(h.alert, "alertAction1")
        // Stacked: one above the other (Cancel goes to the bottom), same column.
        verify(Math.abs(a1.y - a0.y) >= a0.height - 1)
        compare(a0.x, a1.x)
    }

    // ------------------------------------------------------------------ accessibility stacking (F-22)
    Component {
        id: rowComp
        ListSection {
            width: 393
            ListRow { objectName: "row"; title: "Storage used on this phone"; value: "12 GB"; chevron: true }
        }
    }
    function test_listRowStacksValueAtAccessibilitySizes() {
        const s = createTemporaryObject(rowComp, tc)
        const row = find(s, "row")
        const title = find(row, "rowTitle")
        let value = find(row, "rowValue")
        compare(row.height, 44)
        verify(Math.abs(title.y + title.height / 2 - (value.y + value.height / 2)) < 30)  // same line
        setText(9)
        wait(50)
        verify(row.stacked)
        value = find(row, "rowValue")
        verify(value.visible)
        const tp = title.mapToItem(row, 0, 0)
        const vp = value.mapToItem(row, 0, 0)
        verify(vp.y > tp.y + title.height - 1, "value below title: " + vp.y + " vs " + (tp.y + title.height))
        verify(row.height >= KitTheme.leading.body + 22)
        compare(title.wrapMode, Text.WordWrap)
    }

    // ------------------------------------------------------------------ continuous corners (F-14)
    Component {
        id: crComp
        ContinuousRect { width: 100; height: 100; radius: 24; color: "black" }
    }
    function test_continuousCornerIsSofterThanCircular() {
        const r = createTemporaryObject(crComp, tc)
        wait(50)
        // The corner occupies (1 + smoothing) x radius of each edge (a circular corner: 1 x r).
        verify(r._path.indexOf("M 38.400 0") === 0, r._path)
        const img = grabImage(r)          // over the white test window
        verify(img.pixel(1, 1).r > 0.9)   // corner cut away
        verify(img.pixel(50, 1).r < 0.1)  // straight edge
        verify(img.pixel(50, 50).r < 0.1)
        verify(img.pixel(98, 98).r > 0.9)
        // Per-corner radii: a square bottom-left corner.
        r.bottomLeftRadius = 0
        wait(50)
        verify(grabImage(r).pixel(1, 98).r < 0.1)
        // Too short an edge: the smoothing gives way, a capsule ends in a semicircle.
        r.height = 40
        r.radius = 20
        verify(r._path.indexOf("M 20.000 0") === 0, r._path)
    }
}
