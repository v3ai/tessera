# Kit Gallery

Every Tessera.Kit component, live, as a real app (`org.tessera.KitGallery`, Development category).
It is the visual and behavioural reference for app agents and the integration test of the toolkit.

Pages: Navigation (large title collapse, back swipe, bar buttons), Lists (row variants, swipe actions,
pull to refresh), Controls (toggle, segmented, slider, stepper, buttons, search, spinner), Presentation
(sheet, action sheet, alert, context menu), Content (avatar, badge, empty state, icon set), Tab bar,
Motion (spring presets). The "Dark" row overrides the shell's appearance.

```sh
build/bin/tessera-app-kitgallery                       # desktop window
apps/kitgallery/screens/make-screens.sh                # regenerate screens/*.png (home, dark, sheet, menu, ...)
apps/tools/run-nested-app.sh kitgallery out.png        # inside the nested compositor
scripts/test.sh -L app.kitgallery                      # gallery tests + smoke render
```

`GalleryContent.qml` holds the whole UI as an `Item` (tests instantiate it without a window);
`routes` + `go(name)` let screenshot scripts jump to a page:
`{"call":{"objectName":"gallery","method":"go","args":["controls"]}}`.

Tests (`tests/tst_gallery.qml`): every page opens and pops, the dark row restyles the app, controls
change state, overlays open/pick/close, swipe actions and pull to refresh run, the navigation page
collapses its title and pops by edge swipe, tabs and the spring demo respond.
