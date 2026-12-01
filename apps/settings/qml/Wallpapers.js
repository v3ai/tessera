.pragma library
// The shell's built-in wallpapers (modules/wallpaper catalog, ids are the selection keys) with the
// palettes the previews are painted from. The shell renders the real art; these gradients only
// approximate it so the picker needs no shell module.
var items = [
    { id: "dusk",   name: "Dusk",   light: ["#2B3A8F", "#8A4FB8", "#F2765B", "#FFB36B"], dark: ["#0E1440", "#35185E", "#7A2F4C", "#B25A3C"] },
    { id: "meadow", name: "Meadow", light: ["#1F7A6B", "#7CCB8A", "#E8E39A", "#4FA9C9"], dark: ["#06302E", "#12603F", "#4E6B2C", "#145466"] },
    { id: "tides",  name: "Tides",  light: ["#0A3D7A", "#1E7FD0", "#5BC0E8", "#CFF1F7"], dark: ["#050B24", "#0A2457", "#12508C", "#2A7DA8"] },
    { id: "dunes",  name: "Dunes",  light: ["#7A2E3A", "#D8654A", "#F2A55F", "#FBE0A8"], dark: ["#1D0E1C", "#52233A", "#8C4036", "#B8723F"] },
    { id: "glow",   name: "Glow",   light: ["#1A1650", "#FF5D8F", "#FFC15E", "#4DD6E8"], dark: ["#080620", "#9A2F66", "#B8742C", "#1E7E92"] },
    { id: "orchid", name: "Orchid", light: ["#3B1E78", "#C95BE0", "#6F8CFF", "#FFD1F0"], dark: ["#12072E", "#6E2A86", "#2F3C98", "#7A4F7A"] }
]

function nameOf(id) {
    for (var i = 0; i < items.length; ++i)
        if (items[i].id === id) return items[i].name
    return items[0].name
}
