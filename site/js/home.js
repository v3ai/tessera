// Home page: the latest release line and the phone table (data/devices.json, built from
// packaging/devices/devices.yaml by scripts/site-build.py).
import { REPO, releases, versionOf, deviceAssets, bytes, json, el } from "./release.js";

const nameOf = (d) => (d.name.startsWith(d.vendor) ? d.name : `${d.vendor} ${d.name}`);

const released = releases();

async function releaseLine() {
    const line = document.getElementById("release-line");
    try {
        const list = await released;
        if (!list.length)
            return;
        const r = list[0];
        const date = new Date(r.published_at).toLocaleDateString(undefined, { year: "numeric", month: "long", day: "numeric" });
        line.textContent = "";
        line.append(el("a", { href: r.html_url, text: `Version ${versionOf(r)}` }),
                    `${r.prerelease ? " (pre-release)" : ""}, ${date}`);
    } catch (e) {
        line.textContent = "";
    }
}

// One row per phone with an image: its name goes to the release that has the image, then the files
// themselves and the installer. Until GitHub has answered (or if it doesn't) the name goes to the
// list of releases.
async function images(phones) {
    const body = document.querySelector("#phone-images tbody");
    const row = (d, found) => el("tr", {},
        el("td", {}, el("a", { href: found ? found.release.html_url : `https://github.com/${REPO}/releases`, text: nameOf(d) })),
        el("td", {}, ...(found ? found.files.map((f) => el("a", { href: f.url, download: "",
            text: `${f.name.includes("-boot.img") ? "Boot image" : "System image"}, ${bytes(f.size)}` })) : [])),
        el("td", {}, el("a", { href: `flash.html?device=${encodeURIComponent(d.id)}`, text: "Install" })));
    body.replaceChildren(...phones.map((d) => row(d, null)));
    try {
        const list = await released;
        body.replaceChildren(...phones.map((d) => row(d, deviceAssets(list, d.image))));
    } catch (e) {
        // the links to the releases stay
    }
}

// The phones without an image yet are a list to search.
async function phones() {
    const rows = document.getElementById("phone-rows");
    const filter = document.getElementById("phone-filter");
    let devices = [];
    try {
        const all = (await json("data/devices.json")).devices;
        images(all.filter((d) => d.image));
        devices = all.filter((d) => !d.image && d.status !== "unsupported");
    } catch (e) {
        rows.replaceChildren(el("tr", {}, el("td", { colspan: "2", text: "The phone list could not be loaded." })));
        return;
    }
    document.getElementById("phone-count").textContent = `${devices.length} phones we would like to support`;
    const render = () => {
        const q = filter.value.trim().toLowerCase();
        const shown = devices.filter((d) => !q || `${d.vendor} ${d.name} ${d.soc} ${d.id}`.toLowerCase().includes(q));
        rows.replaceChildren(...shown.map((d) => el("tr", {},
            el("td", {}, nameOf(d)),
            el("td", { text: d.soc }))));
        if (!shown.length)
            rows.replaceChildren(el("tr", {}, el("td", { colspan: "2", text: "No phone matches." })));
    };
    filter.addEventListener("input", render);
    render();
}

releaseLine();
phones();
