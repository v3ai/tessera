# Vera branding

Original work by the Vera developers, drawn for this project. It is not
based on, traced from or derived from any other logo. Licensed with the rest
of the repository (GPL-3.0-or-later).

| File | What |
|------|------|
| `vera-logo.svg` | The mark: a "V" drawn as one round-capped gradient stroke over a faint glass copy of itself, 128 x 128 canvas. |
| `vera-logo-text.svg` | Lockup: mark + "Vera" wordmark, 290 x 128. |
| `vera-glow.svg` | The soft highlight the boot splash moves along the V, 64 x 64. |
| `render.sh` | Renders the boot splash layers and previews (needs Inkscape 1.x). |
| `splash-frames.png` | Preview of six splash frames (intro, highlight along the V, rest), for review. |

## The mark

One stroke, 20 units wide, round caps and joins, path `24,30 -> 64,98 -> 104,30`
(two equal arms meeting at a soft point). The stroke has a left-to-right gradient
(`#4AE3C4` teal, `#55AEFF` blue at the centre, `#9A7BFF` violet), user-space so
it stays continuous. Behind it sits the same V in white at 14 % opacity (`#base`),
a "glass" copy that shows when the coloured stroke dims. The coloured stroke is `#full`. The SVG also
holds four copies clipped to the quadrants of the canvas (`seg-0` .. `seg-3`,
in path order: left arm top, left arm bottom, right arm bottom, right arm top),
hidden (`display="none"`; render.sh un-hides them for export). The boot splash
fades them in one by one, then cross-fades to the single `full` layer: stacked
quarter layers show faint seams once scaled and blended, so the built V is
always one image.

The faint base and the white wordmark are made for black / dark backgrounds
(the boot splash, dark UI). On a light background use a dark wordmark (`fill`
of `#wordmark`) and a darker base (e.g. `#000000` at 12 %).

Legibility: the mark reads at 64 px and is drawn at ~390 px on the FP4 boot splash.

## The wordmark

"Vera" set in Inter Display SemiBold (SIL Open Font License), 72 px,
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
`packaging/pmos/postmarketos-ui-tessera/splash-*.png` (`splash-seg-0..3.png`, `splash-base.png` and `splash-full.png`, 512 x 512 each, so the theme stacks them at one position and fades
them one by one; `splash-glow.png`, the travelling highlight; the wordmark 112 px high). Commit them: the pmOS package build does not
run Inkscape. Element ids `seg-0`..`seg-3`, `base`, `full` and `wordmark` are what
`render.sh` cuts out; keep them when editing.

Where the logo is used:

- Boot and shutdown splash on postmarketOS: Plymouth theme `tessera`
  (`packaging/pmos/postmarketos-ui-tessera/tessera.script`); see
  `packaging/pmos/README.md`, "Boot splash".
