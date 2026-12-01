// Deterministic fake web for mock mode: any URL renders as a small original site.
// No network is ever touched. See PageView.qml for the renderer.
.pragma library

var paragraphs = [
    "The first frost arrives later every year, and the old trees seem to know it. Buds that used to wait until the second week of March now open in the first, and the whole slope turns the colour of a faded postcard overnight.",
    "A good habit is to walk the rows before breakfast with nothing in your hands. You notice more that way: the crack in the fence rail, the one branch that leans a little too far, the way the grass stays dark where the water gathers.",
    "Most mistakes are small and recoverable. Cut too much and the tree sulks for a season; cut too little and you get the same tangle you started with. Either way it will forgive you if you pay attention afterwards.",
    "Notes written in the field are rarely tidy. A smudged line about wind direction, a half sentence about which gate sticks, a sketch of a root that looked like a hand. Years later those are the pages everyone reads twice.",
    "There is a quiet satisfaction in tools that wear in rather than wear out. A handle darkened by use, a blade ground down to a slimmer shape than the maker intended, a rope whose knots remember exactly where they were tied.",
    "When the weather turns, the work moves indoors: sorting, labelling, mending, planning. It looks like waiting from the outside, but it is the part of the year where the next one is quietly decided.",
    "Somebody always asks whether it is worth the trouble. The honest answer is that trouble is most of what there is, and the rest is a bowl of something warm at the end of a long afternoon.",
    "Maps of small places are the best kind. They include the stone nobody can move, the puddle that never dries, and the exact spot where the signal drops. None of that fits on a large map, which is why large maps are less useful.",
    "Keep a list of things you did not expect. After a year it reads like a short book, and most of the chapters are about weather or luck, which is to say about everything you did not control.",
    "By late afternoon the light slides sideways through the lower branches and everything looks briefly arranged. Then a cloud crosses, and it is only a field again, which is also fine.",
    "If you take one thing from all of this, take the slow route: it is rarely the shortest, but it is the only one that lets you see the ground you are crossing.",
    "The last entry in the notebook is always unfinished. That is not carelessness; it is simply how a good notebook ends, mid sentence, with the pencil still warm."
]

var taglines = [
    "Notes from the slow lane",
    "Small things, carefully observed",
    "Weekly letters on making and mending",
    "Field guides for ordinary places",
    "Plain words about patient work"
]

function hash(s) {
    var h = 7
    for (var i = 0; i < s.length; ++i)
        h = (h * 31 + s.charCodeAt(i)) >>> 0
    return h
}

function hostOf(url) {
    var m = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\/([^\/?#:]+)/.exec(url)
    return m ? m[1].replace(/^www\./, "") : ""
}

function pathOf(url) {
    var m = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^\/?#]+([^?#]*)/.exec(url)
    return m ? m[1] : ""
}

function queryOf(url) {
    var m = /[?&]q=([^&#]*)/.exec(url)
    if (!m)
        return ""
    try { return decodeURIComponent(m[1].replace(/\+/g, " ")) } catch (e) { return m[1] }
}

function titleCase(s) {
    return s.split(/[-_ ]+/).filter(function (w) { return w.length > 0 }).map(function (w) {
        return w.charAt(0).toUpperCase() + w.slice(1)
    }).join(" ")
}

function siteName(host) {
    var label = host.split(".")[0] || host
    return titleCase(label)
}

// A page description for `url`:
//   { kind: "home"|"article"|"search", host, site, title, heading, byline, tagline, accent (0..5),
//     paras: [text], links: [{text, url}], results: [{title, url, snippet}], query }
function build(url) {
    var host = hostOf(url)
    var path = pathOf(url)
    var h = hash(host)
    var page = { host: host, site: siteName(host), accent: h % 6, tagline: taglines[h % taglines.length],
                 paras: [], links: [], results: [], query: "", byline: "" }
    if (host === "duckduckgo.com" && queryOf(url) !== "") {
        page.kind = "search"
        page.query = queryOf(url)
        page.title = page.query + " - Search"
        page.heading = "Results for “" + page.query + "”"
        var q = page.query
        var slug = q.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")
        var sites = ["orchard", "kiln", "harbor", "pebble", "atlas"]
        for (var i = 0; i < 5; ++i) {
            page.results.push({
                title: titleCase(q) + (i === 0 ? ": a short guide" : i === 1 ? " in practice" : i === 2 ? " - questions answered" : i === 3 ? ", revisited" : " (notes)"),
                url: "https://" + sites[(h + i) % sites.length] + ".example/" + slug + (i > 0 ? "-" + i : ""),
                snippet: paragraphs[(hash(q) + i) % paragraphs.length].slice(0, 110) + "..."
            })
        }
        return page
    }
    var segs = path.split("/").filter(function (x) { return x.length > 0 })
    if (segs.length === 0) {
        page.kind = "home"
        page.title = page.site
        page.heading = page.site
        for (var j = 0; j < 4; ++j) {
            var s = ["pruning-in-march", "slow-software", "tidal-notes", "the-last-notebook"][(h + j) % 4]
            page.links.push({ text: titleCase(s), url: "https://" + host + "/" + s })
        }
        page.paras = [paragraphs[h % paragraphs.length], paragraphs[(h + 3) % paragraphs.length]]
        return page
    }
    page.kind = "article"
    var last = segs[segs.length - 1]
    page.title = titleCase(last)
    page.heading = page.title
    page.byline = "By the " + page.site + " desk  ·  6 min read"
    var start = hash(path) % paragraphs.length
    for (var k = 0; k < 8; ++k)
        page.paras.push(paragraphs[(start + k) % paragraphs.length])
    var rel = ["pruning-in-march", "slow-software", "tidal-notes", "the-last-notebook", "moss", "grafting"]
    for (var r = 0; r < 3; ++r) {
        var slug2 = rel[(hash(path) + r) % rel.length]
        if (slug2 === last)
            slug2 = rel[(hash(path) + r + 1) % rel.length]
        page.links.push({ text: titleCase(slug2), url: "https://" + host + "/" + slug2 })
    }
    return page
}

function escapeHtml(t) {
    return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
}

// The HTML a real server would send for `page` (what the reader extractor reads in mock mode).
// Chrome around the content (navigation, footer, a share box) is there on purpose: the
// extractor has to leave it out.
function toHtml(page) {
    var h = []
    h.push("<!DOCTYPE html><html><head><title>" + escapeHtml(page.title) + " - " + escapeHtml(page.site) + "</title>")
    h.push("<meta property=\"og:site_name\" content=\"" + escapeHtml(page.site) + "\">")
    if (page.kind === "article")
        h.push("<meta name=\"author\" content=\"The " + escapeHtml(page.site) + " desk\">")
    h.push("</head><body><header><nav class=\"site-nav\"><a href=\"/\">" + escapeHtml(page.site) + "</a></nav></header>")
    var i
    if (page.kind === "article") {
        h.push("<main><article><h1>" + escapeHtml(page.heading) + "</h1>")
        for (i = 0; i < page.paras.length; ++i) {
            if (i === 3)
                h.push("<h2>" + escapeHtml(titleCase(page.site + " notes")) + "</h2>")
            if (i === 5)
                h.push("<blockquote>" + escapeHtml(page.paras[i].split(". ")[0]) + ".</blockquote>")
            h.push("<p>" + escapeHtml(page.paras[i]) + "</p>")
        }
        h.push("<div class=\"share-box\"><p>Share this page with someone who would enjoy it, or save it to read later on a slow afternoon.</p></div>")
        h.push("</article></main>")
    } else {
        h.push("<h1>" + escapeHtml(page.heading) + "</h1>")
        for (i = 0; i < page.paras.length; ++i)
            h.push("<p>" + escapeHtml(page.paras[i]) + "</p>")
        h.push("<ul>")
        for (i = 0; i < page.links.length; ++i)
            h.push("<li><a href=\"" + escapeHtml(page.links[i].url) + "\">" + escapeHtml(page.links[i].text) + "</a></li>")
        for (i = 0; i < page.results.length; ++i)
            h.push("<li><a href=\"" + escapeHtml(page.results[i].url) + "\">" + escapeHtml(page.results[i].title) + "</a><p>" + escapeHtml(page.results[i].snippet) + "</p></li>")
        h.push("</ul>")
    }
    h.push("<footer><p>" + escapeHtml(page.site) + " is a sample site of the Tessera mock web.</p></footer></body></html>")
    return h.join("\n")
}
