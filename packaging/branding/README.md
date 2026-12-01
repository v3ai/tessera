# Tessera branding

Original work by the Tessera developers, drawn for this project. It is not
based on, traced from or derived from any other logo. Licensed with the rest
of the repository (GPL-3.0-or-later).

| File | What |
|------|------|
| `tessera-logo.svg` | The mark: a "T" of five rounded tiles over four small chips, 128 x 128 canvas (10 units padding). |
| `tessera-logo-text.svg` | Lockup: mark + "Tessera" wordmark, 392 x 128. |
| `render.sh` | Renders the boot splash layers and previews (needs Inkscape 1.x). |

## The mark

A 3 x 3 grid of tiles (a *tessera* is one tile of a mosaic; the grid also
echoes a home screen). The five tiles that spell a "T" are full-size and
coloured; the four other cells hold small, dim chips. Tiles: 32 units, 6 unit
gaps, corner radius 9; chips: 18 units, radius 5.

Each tile has a top-to-bottom gradient. Colours, in reading order along the
"T" (top-left, top, top-right, middle, bottom):

| Tile | Top | Bottom |
|------|-----|--------|
| `tile-0` top-left | `#4AE3C4` | `#22C7A9` |
| `tile-1` top | `#55AEFF` | `#2F86F5` |
| `tile-2` top-right | `#837FFF` | `#5B55F0` |
| `tile-3` middle | `#B07BFF` | `#8B4CF0` |
| `tile-4` bottom | `#E978E6` | `#C945C9` |
| chips | `#FFFFFF` at 16 % opacity | |

The chips and the white wordmark are made for black / dark backgrounds (the
boot splash, dark UI). On a light background use a dark wordmark (`fill`
of `#wordmark`) and darker chips (e.g. `#000000` at 12 %).

Legibility: the mark reads at 64 px (each tile ~16 px) and is drawn at
~390 px on the FP4 boot splash.

## The wordmark

"Tessera" set in Inter Display SemiBold (SIL Open Font License), 72 px,
letter-spacing -1.5, and converted to outlines, so rendering does not depend
on any installed font. To change it: write the text in an SVG, then
`inkscape in.svg --export-text-to-path --export-plain-svg --export-area-drawing -o out.svg`
and paste the path into `#wordmark`.

## Regenerating PNGs

```sh
packaging/branding/render.sh              # previews in /tmp/logo-preview/
packaging/branding/render.sh ~/previews   # or elsewhere
```

This rewrites the Plymouth layers in
`packaging/pmos/postmarketos-ui-tessera/splash-*.png` (512 x 512 per tile and
for the chips, so the theme stacks them at one position and fades them one by
one; the wordmark 112 px high). Commit them: the pmOS package build does not
run Inkscape. Element ids `tile-0`..`tile-4`, `chips` and `wordmark` are what
`render.sh` cuts out; keep them when editing.

Where the logo is used:

- Boot and shutdown splash on postmarketOS: Plymouth theme `tessera`
  (`packaging/pmos/postmarketos-ui-tessera/tessera.script`); see
  `packaging/pmos/README.md`, "Boot splash".
