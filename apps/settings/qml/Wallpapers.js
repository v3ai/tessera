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
    { id: "orchid", name: "Orchid", light: ["#3B1E78", "#C95BE0", "#6F8CFF", "#FFD1F0"], dark: ["#12072E", "#6E2A86", "#2F3C98", "#7A4F7A"] },
    { id: "aurora", name: "Aurora", light: ["#06323A", "#1FA58A", "#6EE0B0", "#8E7CE8"], dark: ["#020F1A", "#0B4A48", "#1C7A62", "#3A2F7A"] },
    { id: "ember",  name: "Ember",  light: ["#2A0F1E", "#E5483A", "#FF9A4D", "#FFD27A"], dark: ["#0F050C", "#7A2024", "#9A5224", "#7A5A2A"] },
    { id: "lagoon", name: "Lagoon", light: ["#0B4F6C", "#20B2AA", "#9AE6D4", "#F4E9B8"], dark: ["#031C2A", "#0D5E5A", "#25705F", "#6B6A3E"] },
    { id: "petal",  name: "Petal",  light: ["#E8A0B8", "#F7CFD8", "#FFE6C7", "#C9B6F0"], dark: ["#4A2237", "#6B3A4C", "#6E5640", "#3F3466"] },
    { id: "slate",  name: "Slate",  light: ["#20242C", "#3A4250", "#5C6778", "#A9B4C4"], dark: ["#08090C", "#161B24", "#262F3E", "#4A5568"] }
]

// Plain colours (same ids and values as the shell's catalog); `light`/`dark` is the colour in that appearance.
var colors = [
    { id: "black",    name: "Black",    solid: true, light: "#000000", dark: "#000000" },
    { id: "graphite", name: "Graphite", solid: true, light: "#2B2D31", dark: "#1A1B1E" },
    { id: "navy",     name: "Navy",     solid: true, light: "#12264A", dark: "#0A1530" },
    { id: "forest",   name: "Forest",   solid: true, light: "#15402F", dark: "#0C2A1F" },
    { id: "plum",     name: "Plum",     solid: true, light: "#43204A", dark: "#2A1230" },
    { id: "sand",     name: "Sand",     solid: true, light: "#D9C9A6", dark: "#6E6450" },
    { id: "blush",    name: "Blush",    solid: true, light: "#F2C6D2", dark: "#6B4550" },
    { id: "mint",     name: "Mint",     solid: true, light: "#BFE3CF", dark: "#3F5E4D" },
    { id: "sky",      name: "Sky",      solid: true, light: "#BCD8F0", dark: "#3C5870" },
    { id: "lavender", name: "Lavender", solid: true, light: "#D5CCF0", dark: "#4F4A6E" },
    { id: "white",    name: "White",    solid: true, light: "#FFFFFF", dark: "#8E8E93" }
]

// "color:#rrggbb": a custom plain colour (the shell accepts any such id).
function isCustom(id) { return /^color:#[0-9a-fA-F]{6}$/.test(id) }
function customId(hex) { return "color:" + String(hex).toLowerCase() }
function customEntry(id) { return { id: id, name: "Custom", solid: true, light: id.substring(6), dark: id.substring(6) } }

function nameOf(id) {
    if (isCustom(id)) return "Custom"
    for (var i = 0; i < items.length; ++i)
        if (items[i].id === id) return items[i].name
    for (var j = 0; j < colors.length; ++j)
        if (colors[j].id === id) return colors[j].name
    return items[0].name
}
