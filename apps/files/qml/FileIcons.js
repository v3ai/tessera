.pragma library
// File-type glyphs on the shared 24x24 line grid (stroke 2, round caps). Folders use Kit's own
// "folder" icon; everything else is drawn here so each kind reads differently at a glance.
var DOC = "M7 3h7l5 5v13H7zM14 3v5h5"
var paths = {
    "text": DOC + "M10 13h6M10 17h6",
    "pdf": DOC + "M10 18v-5h1.6a1.5 1.5 0 0 1 0 3H10",
    "image": "M4 5h16v14H4zM4 16l5-5 4 4 2-2 5 5M15.5 9.5h.01",
    "audio": "M9 17V5l10-2v12M9 17a3 3 0 1 1-6 0 3 3 0 0 1 6 0zM19 15a3 3 0 1 1-6 0 3 3 0 0 1 6 0z",
    "video": "M4 5h16v14H4zM8 5v14M16 5v14M4 9.5h4M4 14.5h4M16 9.5h4M16 14.5h4",
    "archive": "M4 4h16v5H4zM5.5 9v11h13V9M10 13h4",
    "app": "M5 5h5.5v5.5H5zM13.5 5H19v5.5h-5.5zM5 13.5h5.5V19H5zM13.5 13.5H19V19h-5.5z",
    "other": DOC
}
function glyph(kind) { return paths[kind] !== undefined ? paths[kind] : paths.other }
