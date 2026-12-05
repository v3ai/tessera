// Foundations tokens (docs/specs/foundations.md): text-size table, Bold Text, tracking, fixed
// styles, colours in every appearance/contrast mode, elevation, materials, shapes.
import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 393
    height: 851

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "white"
    }
    Material {
        id: material
        width: 200
        height: 100
        kind: "regular"
        source: backdrop
    }
    Material {
        id: overlayMaterial
        width: 100
        height: 100
        kind: "overlay"
        source: backdrop
    }
    Item {
        id: sheetRoot
        Elevation.elevated: true
        Item {
            id: sheetChild
            Item { id: sheetGrandChild }
        }
    }
    Item {
        id: baseItem
    }
    ShellText {
        id: styled
        text: "Body text"
        textStyle: "body"
    }
    ShellText {
        id: legacy
        text: "Legacy"
        font: Theme.headline
    }

    TestCase {
        name: "Foundations"
        when: windowShown

        readonly property var keys: ["display.textSize", "accessibility.largerText", "accessibility.boldText",
                                     "accessibility.increaseContrast", "accessibility.reduceTransparency", "appearance.accent"]

        function init() {
            ShellState.reset()
            setJson({})
        }
        function cleanup() {
            setJson({})
            ShellState.darkMode = false
        }

        // Sets exactly these settings.json sections (everything else of `keys` removed); LiveSettings
        // applies in-process store changes synchronously.
        function setJson(map) {
            for (var i = 0; i < keys.length; ++i) {
                var parts = keys[i].split(".")
                var section = map[parts[0]] || {}
                if (section[parts[1]] === undefined)
                    SettingsStore.remove(keys[i])
                else
                    SettingsStore.setValue(keys[i], section[parts[1]])
            }
        }

        // ---------------------------------------------------------------- text sizes (F-2)
        function test_textTable() {
            setJson({ display: { textSize: 0 } })
            compare(Theme.caption2.pixelSize, 11)
            compare(Theme.caption1.pixelSize, 11)
            compare(Theme.footnote.pixelSize, 12)
            compare(Theme.body.pixelSize, 14)
            setJson({ display: { textSize: 3 } })
            compare(Theme.body.pixelSize, 17)
            compare(Theme.leading.body, 22)
            compare(Theme.largeTitle.pixelSize, 34)
            compare(Theme.isAccessibilitySize, false)
            setJson({ display: { textSize: 11 }, accessibility: { largerText: true } })
            compare(LiveSettings.textStep, 11)
            compare(Theme.body.pixelSize, 53)
            compare(Theme.leading.body, 62)
            compare(Theme.largeTitle.pixelSize, 60)
            compare(Theme.caption2.pixelSize, 40)
            compare(Theme.isAccessibilitySize, true)
            fuzzyCompare(LiveSettings.textScale, 53 / 17, 0.001)
            // Without "Larger accessibility sizes" the AX steps clamp to xxxLarge.
            setJson({ display: { textSize: 9 } })
            compare(LiveSettings.textStep, 6)
            compare(Theme.body.pixelSize, 23)
        }

        function test_textStyleAndScaled() {
            setJson({ display: { textSize: 3 } })
            var s = Theme.textStyle("body")
            compare(s.font.pixelSize, 17)
            compare(s.leading, 22)
            compare(Theme.textStyle("body", { tight: true }).leading, 20)
            compare(Theme.textStyle("body", { loose: true }).leading, 24)
            compare(Theme.textStyle("body", { emphasized: true }).font.weight, Font.DemiBold)
            compare(Theme.title1Regular.weight, Font.Normal)
            compare(Theme.title1.weight, Font.Bold)
            fuzzyCompare(Theme.scaled(22), 22, 0.001)
            setJson({ display: { textSize: 10 }, accessibility: { largerText: true } })
            fuzzyCompare(Theme.scaled(22, "body"), 22 * 47 / 17, 0.001)
            compare(Theme.textStyle("body", { capped: true }).font.pixelSize, 23)
            compare(Theme.textStyle("body", { scaled: false }).font.pixelSize, 17)
        }

        function test_shellTextUsesLeading() {
            setJson({ display: { textSize: 3 } })
            compare(styled.font.pixelSize, 17)
            compare(styled.lineHeightMode, Text.FixedHeight)
            compare(styled.lineHeight, 22)
            compare(styled.implicitHeight, 22)
            // Legacy callers setting `font` keep working.
            compare(legacy.font.weight, Font.DemiBold)
        }

        // ---------------------------------------------------------------- Bold Text (F-5)
        function test_boldTextStepsUp() {
            setJson({ display: { textSize: 3 } })
            compare(Theme.headline.weight, Font.DemiBold)
            compare(Theme.body.weight, Font.Normal)
            setJson({ display: { textSize: 3 }, accessibility: { boldText: true } })
            compare(Theme.headline.weight, Font.Bold)
            compare(Theme.largeTitle.weight, Font.ExtraBold)
            compare(Theme.caption1.weight, Font.DemiBold)
            compare(Theme.body.weight, Font.DemiBold)
            compare(Theme.weight(Font.Medium), Font.Bold)
            compare(Theme.weight(Font.Light), Font.Normal)
            compare(Theme.weight(Font.Black), Font.Black)
        }

        // ---------------------------------------------------------------- tracking (F-6)
        function test_trackingCurve() {
            setJson({ display: { textSize: 3 } })
            fuzzyCompare(Theme.body.letterSpacing, -0.22, 0.01)
            var expected = Theme.hasDisplayCut ? -0.37 : -0.74
            fuzzyCompare(Theme.largeTitle.letterSpacing, expected, 0.02)
            fuzzyCompare(Theme.tracking(11), 0.05, 0.01)
            fuzzyCompare(Theme.tracking(96), -2.14, 0.02)
            // Computed from the final size: body at xxxLarge (23 pt), in the Display cut when installed.
            setJson({ display: { textSize: 6 } })
            fuzzyCompare(Theme.body.letterSpacing, Theme.tracking(23, Theme.hasDisplayCut), 0.01)
            compare(Theme.body.family, Theme.displayFontFamily)   // 20 pt and up use the Display cut
        }

        // ---------------------------------------------------------------- fixed styles (F-20)
        function test_fixedStyles() {
            setJson({ display: { textSize: 11 }, accessibility: { largerText: true } })
            compare(Theme.fixed.iconLabel.pixelSize, 12)
            compare(Theme.fixed.statusBar.pixelSize, 16)
            compare(Theme.fixed.lockClock.pixelSize, 96)
            compare(Theme.iconLabel.pixelSize, 12)
            compare(Theme.fixed.iconLabel.weight, Font.Normal)
            setJson({ display: { textSize: 11 }, accessibility: { largerText: true, boldText: true } })
            compare(Theme.fixed.iconLabel.weight, Font.DemiBold)
            compare(Theme.fixed.tabBarLabel.weight, Font.Bold)
            compare(Theme.tabularFeatures.tnum, 1)
        }

        // ---------------------------------------------------------------- colours (F-9)
        function rgb(c) { return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)] }

        function test_colourModes() {
            // light
            setJson({})
            ShellState.darkMode = false
            compare(rgb(Theme.blue), [0, 136, 255])
            compare(rgb(Theme.secondaryGroupedBackground), [255, 255, 255])
            fuzzyCompare(Theme.secondaryLabel.a, 0.60, 0.005)
            compare(rgb(Theme.bg("secondaryGrouped", true)), [255, 255, 255])
            // dark
            ShellState.darkMode = true
            compare(rgb(Theme.blue), [0, 145, 255])
            compare(rgb(Theme.secondaryBackground), [28, 28, 30])
            compare(rgb(Theme.bg("secondaryGrouped", false)), [28, 28, 30])
            compare(rgb(Theme.bg("secondaryGrouped", true)), [44, 44, 46])
            compare(rgb(Theme.elevated.background), [28, 28, 30])
            compare(rgb(Theme.opaqueSeparator), [56, 56, 58])
            // IC dark
            setJson({ accessibility: { increaseContrast: true } })
            compare(rgb(Theme.blue), [92, 184, 255])
            compare(rgb(Theme.secondaryBackground), [36, 36, 38])
            compare(rgb(Theme.bg("tertiary", true)), [68, 68, 70])
            fuzzyCompare(Theme.secondaryLabel.a, 0.76, 0.005)
            fuzzyCompare(Theme.fill.a, 0.54, 0.005)
            // IC light
            ShellState.darkMode = false
            compare(rgb(Theme.red), [233, 21, 45])
            compare(rgb(Theme.groupedBackground), [235, 235, 240])
            compare(rgb(Theme.gray), [108, 108, 112])
            ShellState.darkMode = false
        }

        function test_accentChoice() {
            setJson({ appearance: { accent: "pink" } })
            tryCompare(LiveSettings, "accent", "pink")
            ShellState.darkMode = false
            compare(Theme.accent, Theme.pink)
            compare(rgb(Theme.accent), [255, 45, 85])
            ShellState.darkMode = true
            compare(rgb(Theme.accent), [255, 55, 95])
            compare(Theme.link, Theme.accent)
            setJson({ appearance: { accent: "nonsense" } })
            tryCompare(LiveSettings, "accent", "blue")
            compare(Theme.accent, Theme.blue)
        }

        function test_elevationPropagates() {
            compare(sheetRoot.Elevation.elevated, true)
            compare(sheetChild.Elevation.elevated, true)
            compare(sheetGrandChild.Elevation.elevated, true)
            compare(baseItem.Elevation.elevated, false)
            sheetChild.Elevation.elevated = false
            compare(sheetGrandChild.Elevation.elevated, false)
            sheetChild.Elevation.elevated = true
            compare(sheetGrandChild.Elevation.elevated, true)
            sheetRoot.Elevation.elevated = false
            compare(sheetChild.Elevation.elevated, true)  // explicitly set: keeps its own value
            sheetRoot.Elevation.elevated = true
        }

        // ---------------------------------------------------------------- materials (F-7, F-15)
        function tintLayer(m) {
            for (var i = 0; i < m.children.length; ++i)
                if (m.children[i].objectName === "materialTint")
                    return m.children[i]
            return null
        }

        function test_reduceTransparencyIsOpaque() {
            setJson({})
            var layer = tintLayer(material)
            verify(layer)
            if (GraphicsInfo.api === GraphicsInfo.Software)
                verify(layer.color.a < 1)          // translucent fallback on the software renderer
            setJson({ accessibility: { reduceTransparency: true } })
            compare(material.effectsAvailable, false)
            compare(layer.color.a, 1.0)
            ShellState.darkMode = true
            compare(rgb(layer.color), [36, 36, 38])
            compare(tintLayer(overlayMaterial).color.a, 1.0)
            ShellState.darkMode = false
            compare(rgb(layer.color), [248, 248, 250])
        }

        function test_materialDarkStyleAndContrast() {
            setJson({})
            ShellState.darkMode = true
            compare(material.darkStyle, true)
            compare(overlayMaterial.darkStyle, true)
            fuzzyCompare(material.tintColor.a, 0.62, 0.001)
            compare(material.vibrant.label.r, 1)
            setJson({ accessibility: { increaseContrast: true } })
            fuzzyCompare(material.tintColor.a, 0.77, 0.001)
            verify(tintLayer(material).border.width > 0)
            compare(material.vibrant.label.a, 1)
            ShellState.darkMode = false
            compare(material.darkStyle, false)
            compare(overlayMaterial.darkStyle, true)
            compare(material.vibrant.label.r, 0)
        }

        // ---------------------------------------------------------------- shapes (F-13)
        function test_radiusAndSafeArea() {
            compare(Theme.radius.concentric(36, 8, 12), 28)
            compare(Theme.radius.concentric(20, 12, 10), 10)
            compare(Theme.radius.capsule(30), 15)
            compare(Theme.radius.sheet, 28)
            compare(Theme.radius.dock, 28)
            compare(Theme.radius.banner, 24)
            compare(Theme.radius.groupedCard, 26)
            compare(Theme.radius.alert, 30)
            compare(Theme.radius.menu, 22)
            fuzzyCompare(Theme.hairline * Screen.devicePixelRatio, 1, 0.0001)
            compare(Theme.safeArea.bottom, 34)
            compare(Theme.pixelAlign(0.3), Math.round(0.3 * Screen.devicePixelRatio) / Screen.devicePixelRatio)
        }

        // ---------------------------------------------------------------- home grid (homescreen CORE-1)
        function test_homeGrid() {
            compare(Theme.iconSize.app, 60)
            compare(Theme.iconSize.dock, 60)
            compare(Theme.grid.columnPitch, 90)
            compare(Theme.grid.rowPitch, 98)
            compare(Theme.grid.rows, 6)            // the reference keeps its 6 x 4 grid
            compare(Theme.grid.top, 72)
            compare(Theme.grid.firstColumnX, 31.5)
            compare(Theme.grid.widgetOverhang, 4)
            var large = Theme.grid.widgetSize("large")
            compare(large.width, 338)
            compare(large.height, 354)
            compare(Theme.grid.widgetSize("small").width, 158)
            compare(Theme.grid.widgetSize("small").height, 158)
            compare(Theme.grid.widgetSize("medium").width, 338)
            compare(Theme.grid.widgetSize("medium").height, 158)
            var r = Theme.grid.widgetRect(2, 1, 2, 2)
            compare(r.x, 31.5 + 180 - 4)
            compare(r.y, 72 + 98)
            compare(Theme.grid.dockY, 747)
            compare(Theme.grid.dockWidth, 369)
            compare(Theme.folder.panel, 312)
            compare(Theme.folder.columnPitch, 92)
            compare(Theme.folder.radius, 38)
        }
    }
}
