// Home page: the latest release line and the phone table (data/devices.json, built from
// packaging/devices/devices.yaml by scripts/site-build.py).
import { releases, versionOf, json, el } from "./release.js";

async function releaseLine() {
    const line = document.getElementById("release-line");
    try {
        const list = await releases();
        if (!list.length)
            return;
        const r = list[0];
        const date = new Date(r.published_at).toLocaleDateString(undefined, { year: "numeric", month: "long", day: "numeric" });
        line.textContent = "";
        line.append(`Latest: `, el("a", { href: r.html_url, text: `Vera ${versionOf(r)}` }),
                    `${r.prerelease ? " (pre-release)" : ""}, ${date}`);
    } catch (e) {
        line.textContent = "";
    }
}

const STATUS = {
    planned: "Planned",
    builds: "Builds",
    boots: "Boots",
    usable: "Usable",
    supported: "Supported",
    unsupported: "Not supported",
};

async function phones() {
    const rows = document.getElementById("phone-rows");
    const filter = document.getElementById("phone-filter");
    const onlyImages = document.getElementById("phone-images");
    const count = document.getElementById("phone-count");
    let devices = [];
    try {
        devices = (await json("data/devices.json")).devices;
    } catch (e) {
        rows.replaceChildren(el("tr", {}, el("td", { colspan: "4", class: "dim", text: "The phone list could not be loaded." })));
        return;
    }
    const render = () => {
        const q = filter.value.trim().toLowerCase();
        const shown = devices.filter((d) => (!onlyImages.checked || d.image)
            && (!q || `${d.vendor} ${d.name} ${d.soc} ${d.id}`.toLowerCase().includes(q)));
        rows.replaceChildren(...shown.map((d) => el("tr", {},
            el("td", {}, d.name.startsWith(d.vendor) ? d.name : `${d.vendor} ${d.name}`),
            el("td", { class: "dim", text: d.soc }),
            el("td", {}, el("span", { class: `pill ${d.status}`, text: STATUS[d.status] || d.status })),
            el("td", {}, d.image ? el("span", { class: "pill image", text: "image" }) : el("span", { class: "dim", text: "–" })))));
        if (!shown.length)
            rows.replaceChildren(el("tr", {}, el("td", { colspan: "4", class: "dim", text: "No phone matches." })));
        const withImage = devices.filter((d) => d.image).length;
        count.textContent = `${shown.length} shown · ${devices.length} phones in the list, ${withImage} with an image`;
    };
    filter.addEventListener("input", render);
    onlyImages.addEventListener("change", render);
    render();
}

releaseLine();
phones();
