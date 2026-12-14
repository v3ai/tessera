# Icon packs

An icon pack replaces the pictures of the apps on the Home Screen, in the dock, the App Library, search, the app
switcher and notifications. Settings > Home Screen & App Library > Icon Pack lists the installed packs, adds one
from a GitHub project and switches between them; the shell follows at once.

Vera ships no packs and links to none. A pack's icons belong to whoever made them: somebody who adds one has to
check that they may use it. Packs that contain other companies' icons must never be added to this repository, its
images or its website (AGENTS.md, "Legal").

## Adding a pack

Type the project's address (`owner/name`, or the whole `https://github.com/...` address) and tap Download and Use.
Two layouts work:

* **A Vera pack**: pictures named by the app's desktop id, anywhere in the project:

  ```
  org.tessera.Phone.svg
  org.tessera.Phone-dark.svg      optional, for the dark icon style
  org.tessera.Phone-tinted.svg    optional, greyscale, for the tinted style
  org.tessera.Messages.png
  io.github.v3ai.music.svg
  ```

  SVG or PNG, square; 1024 x 1024 and full-bleed is best (`apps/ICONS.md` has the drawing rules: the shell rounds
  the corners). A picture with transparent corners is drawn on a light tile.

* **An Android launcher pack**: the project has an `appfilter.xml`, which says which picture belongs to which
  Android app. Each of Vera's apps takes the picture of the Android app that does the same job (the list is in
  `apps/settings/src/iconpackservice.cpp`), in the largest size the project has, PNG or WebP. Vector drawables
  (`.xml`) cannot be used.

Only the pictures Vera has an app for are downloaded, a few hundred kilobytes.

An app the pack has no picture for keeps its own icon. That includes an app whose Android counterpart borrows
another app's picture (many packs use one picture for phone and contacts), and the calendar with an Android pack:
its icon shows today's date. A Vera pack may replace the calendar's as well.

## Where it is

`$XDG_DATA_HOME/tessera/icon-packs/<id>/` (`$TESSERA_ICON_PACKS` replaces the folder), with the pictures and a
`pack.json` (`name`, `source`). The id ends in a hash of the contents, because the shell caches icons by it: a newer
version of a project is a new folder, and the old one is deleted. A folder made by hand works too; its name may
contain letters, digits, `.`, `_` and `-`.

The pack in use is `homescreen.iconPack` in `settings.json` ("" or missing: Vera's own icons).

* Shell: `modules/core/src/iconpacks.*` (lookup), `TesseraImageProvider::renderAppIcon` (`pack=` in the icon URL),
  `AppIcon.pack`, `LiveSettings.iconPack`.
* Settings: `IconPackService`, `IconPacksPage.qml`.
