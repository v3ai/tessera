# Vera branding

Original work by the Vera developers, drawn for this project. It is not
based on, traced from or derived from any other logo. Licensed with the rest
of the repository (GPL-3.0-or-later).

| File | What |
|------|------|
| `vera-logo.svg` | The mark: a "V" drawn as one round-capped gradient stroke over a faint glass copy of itself, 128 x 128 canvas. |
| `vera-logo-text.svg` | Lockup: mark + "Vera" wordmark, 290 x 128. |
| `render.sh` | Renders the boot splash wordmark and previews (needs Inkscape 1.x). |

## The mark

One stroke, 20 units wide, round caps and joins, path `24,30 -> 64,98 -> 104,30`
(two equal arms meeting at a soft point). The stroke has a left-to-right gradient
(`#4AE3C4` teal, `#55AEFF` blue at the centre, `#9A7BFF` violet), user-space so
it stays continuous. Behind it sits the same V in white at 14 % opacity (`#base`),
a "glass" copy that shows when the coloured stroke dims. The coloured stroke is `#full`. The SVG also
holds four copies clipped to the quadrants of the canvas (`seg-0` .. `seg-3`,
in path order: left arm top, left arm bottom, right arm bottom, right arm top),
hidden (`display="none"`). They were the layers of the old animated boot splash
and are kept for anyone who wants to animate the mark again.

The faint base and the white wordmark are made for black / dark backgrounds
(the boot splash, dark UI). On a light background use a dark wordmark (`fill`
of `#wordmark`) and a darker base (e.g. `#000000` at 12 %).

Legibility: the mark reads at 64 px. Since 0.7.1 the boot splash shows only the wordmark, not the mark.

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

This rewrites the Plymouth image
`packaging/pmos/postmarketos-ui-tessera/splash-wordmark.png` (the wordmark alone, 112 px high).
Commit it: the pmOS package build does not run Inkscape. The element id `wordmark` in
`vera-logo-text.svg` is what `render.sh` cuts out; keep it when editing.

Where the logo is used:

- Boot and shutdown splash on postmarketOS: the wordmark alone, centred on black, fading in once
  (Plymouth theme `tessera`, `packaging/pmos/postmarketos-ui-tessera/tessera.script`); see
  `packaging/pmos/README.md`, "Boot splash".
