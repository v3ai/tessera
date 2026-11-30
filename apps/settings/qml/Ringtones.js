.pragma library
// Names of the ringtones the shell will ship; the picker only stores the id for now (no audio assets yet).
var tones = [
    { id: "pulse",   name: "Pulse" },
    { id: "ripple",  name: "Ripple" },
    { id: "lantern", name: "Lantern" },
    { id: "morning", name: "Morning Dew" },
    { id: "orbit",   name: "Orbit" },
    { id: "chime",   name: "Glass Chime" },
    { id: "quiet",   name: "Quiet Knock" }
]

function nameOf(id) {
    for (var i = 0; i < tones.length; ++i)
        if (tones[i].id === id) return tones[i].name
    return tones[0].name
}
