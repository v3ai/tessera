.pragma library
// App-local glyphs on the 24 x 24 grid (original drawings), for what KitIcons.js lacks.
var paths = {
    "play": "M8 5.2v13.6l11-6.8z",
    "pause": "M7.2 5h3.4v14H7.2zM13.4 5h3.4v14h-3.4z",
    "next": "M5 6v12l9.5-6zM18.5 5.5v13",
    "prev": "M19 6v12l-9.5-6zM5.5 5.5v13",
    "shuffle": "M3.5 7.5h3c5.5 0 5.5 9 11 9h2.5M3.5 16.5h3c1.7 0 2.9-.7 3.9-1.8M13.6 8.6c1-.7 2.1-1.1 3.4-1.1h3M17.5 4.5l3 3-3 3M17.5 13.5l3 3-3 3",
    "repeat": "M4 11v-1a3 3 0 0 1 3-3h12M16 4l3 3-3 3M20 13v1a3 3 0 0 1-3 3H5M8 14l-3 3 3 3",
    "repeat-one": "M4 11v-1a3 3 0 0 1 3-3h12M16 4l3 3-3 3M20 13v1a3 3 0 0 1-3 3H5M8 14l-3 3 3 3M11.2 10.8l1.4-.9v5",
    "queue": "M4 6.5h13M4 11.5h13M4 16.5h6M15 14.5l5.5 3.2-5.5 3.2z",
    "volume-low": "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9.6a3.6 3.6 0 0 1 0 4.8",
    "volume-high": "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9.6a3.6 3.6 0 0 1 0 4.8M18 7a7 7 0 0 1 0 10",
    "volume-off": "M4 9.5h3.5L12 5.5v13l-4.5-4H4z",
    "note": "M9 17.5V6.2l10-2v11.3M9 17.5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0zM19 15.5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z",
    "disc": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 10a2 2 0 1 0 0 4 2 2 0 0 0 0-4z",
    "mic": "M12 3.8a3 3 0 0 0-3 3v4.4a3 3 0 0 0 6 0V6.8a3 3 0 0 0-3-3zM6 11a6 6 0 0 0 12 0M12 17v3.5M9 20.5h6",
    "playlist": "M4 6.5h11M4 11.5h11M4 16.5h6M20 8v8.7M20 16.7a2.2 2.2 0 1 1-4.4 0 2.2 2.2 0 0 1 4.4 0zM20 8l-4.4 1.2",
    "add-next": "M4 6.5h11M4 11.5h7M4 16.5h6M17 12v8M13 16h8",
    "clock": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 7.5V12l3 2",
    "lyrics": "M5 4.5h14a2 2 0 0 1 2 2v8.5a2 2 0 0 1-2 2h-8l-4.2 3.3V17H5a2 2 0 0 1-2-2V6.5a2 2 0 0 1 2-2zM7.5 9h9M7.5 12.5h5.5",
    "output": "M7.3 16.6a7 7 0 1 1 9.4 0M9.6 13.9a3.4 3.4 0 1 1 4.8 0M8 21h8l-4-4.6z",
    "handle": "M5 8.5h14M5 12h14M5 15.5h14"
}

function path(name) {
    return paths[name] !== undefined ? paths[name] : ""
}

// Which glyphs are drawn solid.
function solid(name) {
    return name === "play" || name === "pause" || name === "next" || name === "prev"
}
