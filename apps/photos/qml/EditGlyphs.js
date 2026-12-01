// Line glyphs for the editor tools, 24 x 24 grid, stroked (original work).
.pragma library

const circle = "M3 12 a9 9 0 1 0 18 0 a9 9 0 1 0 -18 0"

const paths = {
    au: "M5 19 L15 9 M13 7 l4 4 M18 3 v3 M16.5 4.5 h3 M20 10 v2 M19 11 h2 M10 3 v2 M9 4 h2",
    ex: circle + " M7 9.5 h4.5 M9.25 7.25 v4.5 M12.5 15 h4.5",
    hi: circle + " M12 3 v18 M12 7 h6.5 M12 11 h8.5 M12 15 h8 M12 19 h4.5",
    sh: circle + " M12 3 v18 M5.5 7 h6.5 M3.5 11 h8.5 M4 15 h8 M7.5 19 h4.5",
    co: circle + " M12 3 v18 M12 5 a7 7 0 0 1 0 14",
    br: "M8 12 a4 4 0 1 0 8 0 a4 4 0 1 0 -8 0 M12 2.5 v2 M12 19.5 v2 M2.5 12 h2 M19.5 12 h2 M5.3 5.3 l1.4 1.4 M17.3 17.3 l1.4 1.4 M5.3 18.7 l1.4 -1.4 M17.3 6.7 l1.4 -1.4",
    bp: circle + " M9.5 12 a2.5 2.5 0 1 0 5 0 a2.5 2.5 0 1 0 -5 0",
    sa: "M12 3 C12 3 5 10.5 5 14.5 a7 7 0 0 0 14 0 C19 10.5 12 3 12 3 Z",
    vi: "M12 3 C12 3 5 10.5 5 14.5 a7 7 0 0 0 14 0 C19 10.5 12 3 12 3 Z M8.5 14.5 a3.5 3.5 0 0 0 3.5 3.5",
    wa: "M10 4.5 a2 2 0 0 1 4 0 v9.5 a4 4 0 1 1 -4 0 Z M12 9 v7.5",
    ti: "M12 3 C12 3 5 10.5 5 14.5 a7 7 0 0 0 14 0 C19 10.5 12 3 12 3 Z M12 3 v18.5",
    sp: "M12 4 L20.5 19 H3.5 Z",
    vg: "M3.5 5 h17 v14 h-17 Z M7.5 12 a4.5 3.5 0 1 0 9 0 a4.5 3.5 0 1 0 -9 0",
    flip: "M12 3 v18 M9 6.5 L3.5 17.5 H9 Z M15 6.5 L20.5 17.5 H15 Z",
    rotate: "M4 12 a8 8 0 1 0 2.3 -5.6 M4 4 v5 h5",
}

function path(name) {
    return paths[name] || ""
}
