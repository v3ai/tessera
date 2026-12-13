// Releases from the GitHub API (api.github.com allows cross-site reads; the file downloads
// themselves do not, which is why the installer has the user download and drop the files).
export const REPO = "v3ai/tessera";

// Plain promise chains, no async/await: findImages() also runs in tst_sitejs (QJSEngine).
export function releases() {
    return fetch(`https://api.github.com/repos/${REPO}/releases?per_page=20`, {
        headers: { Accept: "application/vnd.github+json" },
    }).then((r) => {
        if (!r.ok)
            throw new Error(`GitHub answered ${r.status}${r.status === 403 ? " (rate limit: try again in a while)" : ""}`);
        return r.json();
    }).then((list) => list.filter((x) => !x.draft));
}

export function versionOf(release) {
    return release.tag_name.replace(/^v/, "");
}

// The newest release that has every file of `files` (role -> name template) for `device`.
// Returns {release, version, files: {role: {name, size, sha256, url}}} or null.
export function findImages(list, device, files) {
    for (const rel of list) {
        const version = versionOf(rel);
        const found = {};
        let all = true;
        for (const [role, template] of Object.entries(files)) {
            const name = template.split("{version}").join(version).split("{device}").join(device);
            const a = rel.assets.find((x) => x.name === name);
            if (!a) {
                all = false;
                break;
            }
            found[role] = {
                name,
                size: a.size,
                sha256: (a.digest || "").startsWith("sha256:") ? a.digest.slice(7) : null,
                url: a.browser_download_url,
            };
        }
        if (all)
            return { release: rel, version, files: found };
    }
    return null;
}

// Every file of `device` in the newest release that has any: what the image workflow attaches,
// vera-<version>-<device>[-boot|-lk2nd].img.zst, also split into .part-NN pieces. Phones the web
// installer can't install show these. Returns {release, version, files: [{name, size, url}]} or
// null. (A plain prefix test is not enough: pine64-pinephone is a prefix of pine64-pinephonepro.)
export function deviceAssets(list, device) {
    const tail = /^(-boot|-lk2nd)?\.img\.zst(\.part-\d+)?$/;
    for (const rel of list) {
        const version = versionOf(rel);
        const base = `vera-${version}-${device}`;
        const files = rel.assets
            .filter((a) => a.name.startsWith(base) && tail.test(a.name.slice(base.length)))
            .map((a) => ({ name: a.name, size: a.size, url: a.browser_download_url }))
            .sort((a, b) => a.name.localeCompare(b.name));
        if (files.length)
            return { release: rel, version, files };
    }
    return null;
}

export function bytes(n) {
    if (n >= 1e9) return (n / 1e9).toFixed(2) + " GB";
    if (n >= 1e6) return (n / 1e6).toFixed(1) + " MB";
    if (n >= 1e3) return (n / 1e3).toFixed(0) + " kB";
    return n + " B";
}

export function json(path) {
    return fetch(path).then((r) => {
        if (!r.ok)
            throw new Error(`${path}: ${r.status}`);
        return r.json();
    });
}

export function el(tag, attrs = {}, ...children) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
        if (k === "class") e.className = v;
        else if (k === "text") e.textContent = v;
        else e.setAttribute(k, v);
    }
    for (const c of children)
        e.append(c);
    return e;
}
