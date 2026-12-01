# Core / Kit requests from the Weather app

Everything below has a local workaround in `apps/weather`; nothing blocks the app.

## 1. Kit: horizontal pager with page dots (`PagerView`)

**What**: a swipe-between-pages container (snap one page, spring settle, rubber band at both ends)
plus a `PageDots` indicator.
**Why**: Weather, Photos, onboarding and widgets all need it. Weather hand-rolls it with a
`ListView` (`snapMode: SnapOneItem`, `highlightRangeMode: StrictlyEnforceRange`) and a row of dots,
so programmatic jumps needed a workaround: Weather now drives `contentX` with a KitSpring while
the ListView's highlight range is switched off (HomeView.jumpTo).
**Proposed API**: `PagerView { model; delegate; currentIndex; onPageChanged }`,
`PageDots { count; index; onSelected(i) }` (dot hit areas >= 44 pt wide in total, haptic tick on change).

## 2. Kit: `SwipeActions` for rounded cards

**What**: a mode where the face is transparent and the action buttons only exist while the row is
moved (or are clipped to the face's rounded shape).
**Why**: the Places list uses 20 pt rounded cards with gaps between them. With a rectangular
clip and always-present buttons a red fringe shows at the rounded corners. Weather works around it by
binding `actions` to `revealed > 0.5`, which re-creates the buttons on the first frame of a drag.
**Proposed API**: `SwipeActions { hideActionsWhenClosed: true }` and a `cornerRadius` that also
rounds the outer clip.

## 3. Kit: `PullToRefresh` colour

**What**: `color` (indicator tint) on `PullToRefresh` / `Spinner` usage inside it.
**Why**: the indicator uses `secondaryLabel`, which is dark grey on the saturated sky backgrounds
(and nearly invisible on the thunderstorm sky in light mode). Weather would pass white.

## 4. Kit: `KitIcon` and software rendering clip

**What**: `KitIcon` draws with `Shape.CurveRenderer`; on the software scene graph (headless
screenshots, `TESSERA_APP_SOFTWARE=1`) such shapes ignore the `clip: true` of an ancestor, so a
half-visible hourly cell paints its glyph outside its card in screenshots. Text and rectangles clip
correctly, and the GL renderer is expected to as well (not verified on device).
**Proposed**: render icons as `GeometryRenderer` when the renderer is software, or document it.
**Workaround now**: Weather draws its glyphs with a local `Glyph` item (a Canvas fed the same SVG
path on the software renderer, KitIcon on GL); `layer.enabled` on the card did not help (blank or
offset layers on software).

## 5. Build: `.qsb` shader support in `tessera_add_app`

**What**: an optional `SHADERS foo.frag ...` argument that runs `qt_add_shaders` into the app's
QML module.
**Why**: the sky background is plain items (gradient + translucent shapes) because apps cannot
ship compiled shaders yet and `ShaderEffect` does not render on the software renderer used by
screenshots and tests anyway. A fragment shader (clouds as noise, sun glow, lightning flicker)
would be cheaper and prettier on the phone's GPU. The app would keep the item based fallback.

## 6. Shell: current location

**What**: a way for apps to learn the device's position (GeoClue over D-Bus needs a permission
decision the shell would own), or a shell setting with a "home place".
**Why**: Weather has no "My location" card; the first place must be searched for. With a shell
provided position the app would add a pinned first page.
**Proposed**: shell exposes the GeoClue agent and a per-app grant (like microphone), or writes
`location` (lat, lon, name, timestamp) to the shared settings store when the user allows it.

## 7. Shell: widgets and the lock screen can reuse the forecast

**What**: a documented, stable cache contract so a home screen widget can show the weather without
its own network code.
**Today**: Weather writes `$XDG_DATA_HOME/org.tessera.Weather/locations.json` (places, `imperial`)
and `$XDG_CACHE_HOME/org.tessera.Weather/forecast-<lat>_<lon>.json` (parsed forecast, see
`apps/weather/src/weatherparser.h`; `fetchedAt` is UTC ms, all other times are the place's
wall-clock read as UTC). The widgets module may read these read-only until a proper service exists.

## 8. Kit: `ListRow` swallows clicks on trailing controls

**What**: `ListRow`'s full-row `MouseArea` is declared after the trailing content, so a control
inside (the units `SegmentedControl`) never gets the press unless the row sets `selectable: false`.
Worth a line in the Kit README, or declare the area below `trailingContent`.

## 9. Kit: card material with backdrop blur for app content

**What**: a `Material`-like item for apps that blurs what is behind it inside the app window (the
spec's weather cards: ~35 % fill over a blurred sky; also the floating bars in Browser and Files).
**Why**: without blur the cards need a denser fill (55-60 %) so rain and clouds stay quiet behind
text. Weather blurs its bottom toolbar on GL with a local ShaderEffectSource + MultiEffect, which
is per app and costs a full-page source.
**Proposed API**: `KitMaterial { source: <item behind>; tint; tintAlpha; radius }` that falls back
to the tint on the software renderer.
