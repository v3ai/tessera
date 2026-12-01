# Requests from the Photos app

## Kit: ListSection footer binding loop when the section starts hidden
- Status: done (Kit): the footer no longer binds its height to `visible`; tst_kitlists `test_footerSetWhileHiddenHasNoBindingLoop`. The Albums Loader can go.
- Need: `ListSection.footerText` has `height: visible ? implicitHeight : 0`. A section whose
  ancestors are not visible yet at creation (inside a `Sheet` that has not been presented) logs
  `Binding loop detected for property "height"` once the footer is non-empty. Any app test fails on it.
- Why: sheets with grouped lists and a footer are common (share sheet, pickers).
- Proposed API: no API change. Make the height not depend on `visible` (use `text !== ""` instead).
- Also: Photos creates its Albums tab lazily (`Loader` in `Main.qml`) to dodge this; once fixed the Loader can go.
- Workaround meanwhile: Photos puts the footer text of its share sheet in a plain `KitText`
  below the section.

## Kit: single-line text field
- Status: done (Kit): `KitTextField` (`style: "rounded"` for the inset look).
- Need: a `TextField` component (rounded inset field, placeholder, clear button, `accepted`).
- Why: naming an album ("New Album", "Rename Album") needs one; `SearchField` has the wrong look
  and a Cancel button.
- Proposed API: `KitTextField { text; placeholder; onAccepted; onTextEdited }`, 44 pt high, grouped
  row background, focus ring-less.
- Workaround meanwhile: a styled `TextInput` inside a `Sheet` (`PhotoActions.qml`).

## Kit: toast / snackbar
- Status: open
- Need: a transient pill at the bottom ("Added to Holiday", "Moved to Recently Deleted").
- Proposed API: `Toast { id: t }`, `t.show(text, durationMs?)`, hosted in `AppWindow.overlay`, above the
  tab bar, spring in/out.
- Workaround meanwhile: `PhotoActions.qml` draws its own.

## Kit: zoomable image container
- Status: open
- Need: a component for pinch / double-tap zoom with anchoring, rubber band at the limits and a
  hand-off to the parent pager (no paging while zoomed). Photos has `ZoomPhoto.qml`; Files (image
  preview), Messages and Browser will want the same.
- Proposed API: `ZoomView { source; maxZoom; readonly zoomed; onTapped; function toggleZoom(x, y) }`.
- Notes from building it: `TapHandler.tapCount` and `doubleTapped` are unreliable with the Qt Test
  mouse (synthetic timestamps) and an interactive
  `Flickable` holds the press grab, so taps while zoomed need a `MouseArea` inside its content.
  `ZoomPhoto.qml` documents the workaround (wall clock double tap + MouseArea).

## Kit: icons
- Status: open
- Need: `crop`, `rotate-left`, `wand` (enhance), `image`, `heart-fill`, `folder-plus`, `copy` variants.
- Why: the editor and album actions use the closest existing glyphs (`refresh`, `sun`, `folder`).
- Workaround meanwhile: existing names; `KitIcon.filled` for the favourite heart.

## Kit: bottom bar slot / tab page container
- Status: open (already listed in the Kit's own gaps)
- Need: a container that owns a `TabBar`, hides it for pushed pages and while a page shows its own
  bottom toolbar (selection bar), with the slide done by one spring.
- Workaround meanwhile: `Main.qml` slides its `TabBar` with a `KitSpring` driven by
  `NavigationStack.depth` and `UiHost.tabsHidden`; `SelectionBar.qml` is the page toolbar.

## Shell / compositor: file access for the Pictures folders
- Status: open
- Need: confirm that app processes can read and write `$XDG_PICTURES_DIR` (and `~/DCIM`) on the
  device image, and that its `AppDataLocation` (`$XDG_DATA_HOME/org.tessera.Photos`) is writable (state file and the Recently
  Deleted folder).
- Why: Photos moves deleted files into `RecentlyDeleted/` next to its state file, and watches
  `<Pictures>/Camera` with inotify.
- Proposed API: none (plain files). If apps are ever sandboxed, grant these two directories.

## Shell: a share service
- Status: open
- Need: a way for an app to hand a file to another app or device ("Send to device", mail, Messages):
  e.g. a `tessera-share://` launch with a file list, or a D-Bus `org.tessera.Share.Send(paths, kind)`.
- Why: Photos shows a share sheet whose entries are placeholders.
- Proposed API: `org.tessera.Share` on the session bus with `Targets() -> [{id, name, icon}]` and
  `Send(targetId, [paths])`.
- Workaround meanwhile: the sheet says sharing is not available yet.

## Camera app: save location
- Status: informational (for the Camera app owner)
- Need: Camera saves photos to `$XDG_PICTURES_DIR/Camera` (fallback `~/Pictures/Camera`) with names
  like `IMG_20251101_090000.jpg` (Photos reads the time from the name first, then the file time).
  Photos watches that folder and picks new files up within a second; it also scans `~/DCIM`.

## Kit: chrome bars without a blur let content read through
- Status: open (worked around in Photos)
- What: `TabBar` and the `Page` nav bar paint `KitTheme.chromeFill` (94 % opaque), which is meant to
  sit on a blur. Without one (software renderer, no material yet) list text and photos read through
  both bars (spec apps-media 5.1.4 / T5, "ghosted large title" over the Years / Months cards).
- Workaround: Photos puts an opaque backing of the same colour behind its `TabBar`
  (`PhotosContent.qml`, `tabBarBacking`); the nav bar is still see-through.
- Proposed: draw an opaque fallback (or a `KitMaterial` with an opaque software path) under both
  bars when no blur is available; or `TabBar { opaqueFallback: true }` / `Page { barOpaque: true }`.

## Kit: page subtitle under the large title
- Status: done (Kit): `Page.subtitle` / `largeSubtitle`.
- What: the Library wants a date-span subtitle (`14 Oct – 28 Nov 2025`) under the `Library` title
  that stays visible while the grid is scrolled to the newest photos (the large title is collapsed
  then). Photos shows it as a small floating capsule under the nav bar (`dateSpanPill`).
- Proposed: `Page { subtitle: "..." }`, drawn under the large title and under the inline title.

## Kit app runner: `call` steps with more than two arguments
- Status: done (Kit): `call` passes up to 10 arguments; `setColumnsAnimated` with `[3,196,400]` works from a script, `zoomToColumns(n)` is no longer needed.
- What: `apprunner.cpp` invokes `call` methods with at most two arguments, so the spec's
  `{"call":{"objectName":"allGrid","method":"setColumnsAnimated","args":[3,196,400]}}` fails
  ("cannot call"). Photos adds a one-argument `zoomToColumns(n)` for scripts.
- Proposed: pass up to 10 arguments (`QGenericArgument` list) in the runner.
