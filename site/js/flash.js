// Web installer: flashes a Vera release onto a phone over WebUSB fastboot, following the
// phone's plan in data/flash.json (packaging/devices/flash.json). No per-phone code here.
import { FastbootDevice, setDebugLevel } from "../vendor/fastboot.mjs";
import { releases, findImages, bytes, json, el } from "./release.js";
import { sparseHeader, rechunk, sparseFromRaw } from "./sparse.js";

const $ = (id) => document.getElementById(id);
const STEPS = ["step-phone", "step-ready", "step-files", "step-connect", "step-install", "step-done"];
// A RAW chunk is sent in one piece: keep pieces well under any bootloader's download limit.
const MAX_CHUNK = 64 * 1024 * 1024;

const state = {
    plans: {},
    names: {},
    device: "",     // pmbootstrap device of the chosen phone
    plan: null,
    images: null,   // findImages() result
    ready: {},      // role -> name of the unpacked file in private storage
    fastboot: null,
    facts: null,
    busy: false,
};

function log(...parts) {
    const line = `[${new Date().toLocaleTimeString()}] ${parts.join(" ")}\n`;
    $("log").textContent += line;
}

function note(kind, ...content) {
    return el("div", { class: `note ${kind}` }, ...content);
}

function unlock(stepId) {
    // Open every step up to stepId, lock the ones after it.
    const upto = STEPS.indexOf(stepId);
    STEPS.forEach((id, i) => {
        const s = $(id);
        s.classList.toggle("locked", i > upto);
        s.classList.toggle("current", i === upto);
        s.classList.toggle("complete", i < upto);
    });
}

function supportProblems() {
    const p = [];
    if (!("usb" in navigator)) p.push("usb");
    if (!(navigator.storage && navigator.storage.getDirectory)) p.push("storage");
    if (!window.isSecureContext) p.push("secure");
    return p;
}

// ---- 1. Phone -------------------------------------------------------------------------------
async function loadPhones() {
    const select = $("phone");
    try {
        const [flash, devices] = await Promise.all([json("data/flash.json"), json("data/devices.json")]);
        state.plans = flash.devices;
        for (const d of devices.devices)
            if (d.image)
                state.names[d.image] = d.name.startsWith(d.vendor) ? d.name : `${d.vendor} ${d.name}`;
    } catch (e) {
        select.replaceChildren(el("option", { value: "", text: "Could not load the phone list" }));
        log("phone list:", e.message);
        return;
    }
    const opts = Object.keys(state.plans)
        .sort((a, b) => (state.names[a] || a).localeCompare(state.names[b] || b))
        .map((id) => el("option", { value: id, text: state.names[id] || id }));
    select.replaceChildren(el("option", { value: "", text: "Choose…" }), ...opts,
        el("option", { value: "other", text: "My phone is not listed" }));
    const fromUrl = new URLSearchParams(location.search).get("device");
    if (fromUrl && state.plans[fromUrl]) {
        select.value = fromUrl;
        choosePhone();
    }
}

function choosePhone() {
    const id = $("phone").value;
    $("phone-other").hidden = id !== "other";
    resetFrom("step-ready");
    if (!id || id === "other") {
        state.device = "";
        state.plan = null;
        unlock("step-phone");
        return;
    }
    state.device = id;
    state.plan = state.plans[id];
    const p = state.plan;
    $("unlock-text").textContent = p.unlock || "Unlock the phone's bootloader first (the phone maker explains how). Unlocking erases the phone.";
    $("fastboot-text").textContent = p.fastboot_mode || "Start the phone in fastboot mode.";
    if (p.guide) {
        $("guide-line").hidden = false;
        $("guide-link").href = `https://github.com/v3ai/tessera/blob/main/${p.guide}`;
    } else {
        $("guide-line").hidden = true;
    }
    history.replaceState(null, "", `?device=${encodeURIComponent(id)}`);
    renderPlan();
    unlock("step-ready");
    readyChanged();
}

function resetFrom(stepId) {
    if (stepId === "step-ready") {
        $("ok-unlocked").checked = false;
        $("ok-erase").checked = false;
    }
    if (STEPS.indexOf(stepId) <= STEPS.indexOf("step-files")) {
        state.images = null;
        state.ready = {};
        $("file-list").replaceChildren();
    }
    if (STEPS.indexOf(stepId) <= STEPS.indexOf("step-connect")) {
        $("facts").hidden = true;
        $("device-notes").replaceChildren();
        state.facts = null;
    }
    $("ok-go").checked = false;
    $("install-status").replaceChildren();
}

// ---- 2. Before you start --------------------------------------------------------------------
function readyChanged() {
    if (!state.plan)
        return;
    if ($("ok-unlocked").checked && $("ok-erase").checked) {
        unlock("step-files");
        if (!state.images)
            findFiles();
        else if (Object.keys(state.ready).length === Object.keys(state.images.files).length)
            unlock(state.facts ? "step-install" : "step-connect");
    } else {
        unlock("step-ready");
    }
}

// ---- 3. Files -------------------------------------------------------------------------------
async function findFiles() {
    const intro = $("files-intro");
    intro.textContent = "Looking up the newest release…";
    let list;
    try {
        list = await releases();
    } catch (e) {
        intro.textContent = `The releases could not be loaded: ${e.message}`;
        return;
    }
    const found = findImages(list, state.device, state.plan.files);
    if (!found) {
        intro.textContent = "";
        intro.append("No release has images for this phone yet. See ",
            el("a", { href: "https://github.com/v3ai/tessera/releases", text: "the releases" }), ".");
        return;
    }
    state.images = found;
    intro.textContent = "";
    intro.append(`Download these files from `,
        el("a", { href: found.release.html_url, text: `Vera ${found.version}` }),
        found.release.prerelease ? " (pre-release)" : "", ", then drop them below.");
    $("ok-go-text").textContent = `Erase this phone and install Vera ${found.version}.`;
    renderPlan();
    const rows = Object.entries(found.files).map(([role, f]) => {
        const row = el("div", { class: "file", id: `file-${role}` },
            el("div", {}, el("a", { class: "name", href: f.url, download: "", text: f.name }),
               el("div", { class: "meta", text: `${bytes(f.size)}${f.sha256 ? "" : " · no checksum published"}` })),
            el("div", { class: "state", text: "Not added yet" }));
        return row;
    });
    $("file-list").replaceChildren(...rows);
}

function setFileState(role, text, kind = "") {
    const s = $(`file-${role}`).querySelector(".state");
    s.textContent = text;
    s.className = `state ${kind}`;
}

function fileProgress(role, value) {
    const row = $(`file-${role}`);
    let bar = row.querySelector("progress");
    if (value === null) {
        if (bar) bar.remove();
        return;
    }
    if (!bar) {
        bar = el("progress", { max: "1" });
        row.append(bar);
    }
    bar.value = value;
}

async function addFiles(files) {
    if (!state.images || state.busy)
        return;
    const byName = {};
    for (const [role, f] of Object.entries(state.images.files))
        byName[f.name] = role;
    const queue = [];
    for (const file of files) {
        const role = byName[file.name];
        if (!role) {
            log(`ignored ${file.name}: not one of the files for this phone`);
            continue;
        }
        queue.push([role, file]);
    }
    if (!queue.length) {
        $("drop").after(note("warn", "Those aren't the files for this phone. Drop the files listed above, with their names unchanged."));
        return;
    }
    state.busy = true;
    try {
        for (const [role, file] of queue)
            await unpack(role, file);
    } finally {
        state.busy = false;
    }
    if (Object.keys(state.ready).length === Object.keys(state.images.files).length)
        unlock(state.facts ? "step-install" : "step-connect");
}

function unpack(role, file) {
    const want = state.images.files[role];
    if (file.size !== want.size) {
        setFileState(role, `Wrong size (${bytes(file.size)}): download it again`, "bad");
        return Promise.resolve();
    }
    const target = `vera-${role}.img`;
    setFileState(role, "Checking and unpacking…");
    fileProgress(role, 0);
    log(`unpacking ${file.name} (${bytes(file.size)})`);
    return new Promise((resolve) => {
        const worker = new Worker(new URL("./unpack-worker.js", import.meta.url), { type: "module" });
        worker.onmessage = async (ev) => {
            const m = ev.data;
            if (m.type === "progress") {
                fileProgress(role, m.read / m.total);
                return;
            }
            worker.terminate();
            fileProgress(role, null);
            if (m.type === "error") {
                setFileState(role, `Could not unpack: ${m.message}`, "bad");
                log(`${file.name}: ${m.message}`);
                delete state.ready[role];
            } else if (want.sha256 && m.sha256 !== want.sha256) {
                setFileState(role, "Checksum does not match the release: download it again", "bad");
                log(`${file.name}: sha256 ${m.sha256}, release says ${want.sha256}`);
                delete state.ready[role];
                await removeStored(target);
            } else {
                setFileState(role, want.sha256 ? `Verified · ${bytes(m.written)} unpacked` : `Unpacked (${bytes(m.written)}), not verified`, "ok");
                log(`${file.name}: ok, sha256 ${m.sha256}, ${m.written} bytes unpacked`);
                state.ready[role] = target;
            }
            resolve();
        };
        worker.onerror = (e) => {
            worker.terminate();
            fileProgress(role, null);
            setFileState(role, `Could not unpack: ${e.message || "worker failed"}`, "bad");
            resolve();
        };
        worker.postMessage({ file, name: target });
    });
}

async function storedFile(name) {
    const root = await navigator.storage.getDirectory();
    return (await root.getFileHandle(name)).getFile();
}

async function removeStored(name) {
    try {
        const root = await navigator.storage.getDirectory();
        await root.removeEntry(name);
    } catch (e) { /* already gone */ }
}

// ---- 4. Connect -----------------------------------------------------------------------------
async function connect() {
    $("connect-help").hidden = true;
    $("device-notes").replaceChildren();
    const fb = state.fastboot || new FastbootDevice();
    try {
        await fb.connect();
    } catch (e) {
        log("connect:", e.message || e);
        $("connect-help").hidden = false;
        return;
    }
    state.fastboot = fb;
    const get = async (v) => { try { return await fb.getVariable(v); } catch (e) { return null; } };
    const facts = {
        product: await get("product"),
        unlocked: await get("unlocked"),
        slot: await get("current-slot"),
        maxDownload: await get("max-download-size"),
        version: await get("version-bootloader"),
    };
    state.facts = facts;
    log("connected:", JSON.stringify(facts));
    const dl = $("facts");
    dl.replaceChildren(
        el("dt", { text: "Phone" }), el("dd", { text: facts.product || "unknown" }),
        el("dt", { text: "Bootloader" }), el("dd", { text: facts.unlocked === "yes" ? "unlocked" : facts.unlocked === "no" ? "locked" : "unknown" }),
        el("dt", { text: "Active slot" }), el("dd", { text: facts.slot || "–" }));
    dl.hidden = false;
    const notes = $("device-notes");
    const name = state.names[state.device] || state.device;
    if (facts.unlocked === "no") {
        notes.append(note("bad", "The bootloader is locked. Unlock it first (step 2), then connect again."));
        unlock("step-connect");
        return;
    }
    const products = state.plan.product || [];
    const mismatch = products.length && !products.includes(facts.product);
    if (mismatch || facts.unlocked !== "yes") {
        const box = el("input", { type: "checkbox", id: "ok-mismatch" });
        const reasons = [];
        if (mismatch) reasons.push(`This phone calls itself "${facts.product || "unknown"}", not ${products.map((p) => `"${p}"`).join(" or ")} like a ${name}.`);
        if (facts.unlocked !== "yes") reasons.push("It doesn't say whether its bootloader is unlocked.");
        notes.append(note("warn", reasons.join(" "), " Installing the wrong image can leave a phone that doesn't start.",
            el("label", { class: "check" }, box, ` This is a ${name} with an unlocked bootloader; continue.`)));
        box.addEventListener("change", () => unlock(box.checked ? "step-install" : "step-connect"));
        unlock("step-connect");
        return;
    }
    notes.append(note("good", `Connected to a ${name} in fastboot mode.`));
    unlock("step-install");
}

// ---- 5. Install -----------------------------------------------------------------------------
function describe(step) {
    if ("run" in step) return ["fastboot", step.run.replace(":", " ")];
    if ("erase" in step) return ["fastboot erase", step.erase];
    if ("flash" in step) return ["fastboot flash", `${step.flash} ${state.images ? state.images.files[step.file].name.replace(/\.zst$/, "") : step.file}`];
    if ("reboot" in step) return ["fastboot reboot", step.reboot];
    return ["", ""];
}

function renderPlan() {
    const items = state.plan.steps.map((s, i) => {
        const [cmd, arg] = describe(s);
        return el("li", { id: `plan-${i}` }, el("span", { class: "mark" }),
            el("span", {}, s.label || cmd, " ", el("code", { text: `${cmd} ${arg}`.trim() })));
    });
    $("plan").replaceChildren(...items);
}

async function downloadLimit() {
    try {
        const v = await state.fastboot.getVariable("max-download-size");
        if (v) return parseInt(v, 16);
    } catch (e) { /* fall through */ }
    return 512 * 1024 * 1024;
}

async function install() {
    if (state.busy)
        return;
    state.busy = true;
    $("install").disabled = true;
    const status = $("install-status");
    const bar = $("install-progress");
    status.replaceChildren();
    let wake = null;
    try { wake = await navigator.wakeLock.request("screen"); } catch (e) { /* optional */ }
    const leave = (e) => { e.preventDefault(); e.returnValue = ""; };
    window.addEventListener("beforeunload", leave);
    const fb = state.fastboot;
    const steps = state.plan.steps;
    let i = 0;
    try {
        const limit = await downloadLimit();
        for (; i < steps.length; i++) {
            const s = steps[i];
            const item = $(`plan-${i}`);
            item.className = "running";
            bar.hidden = true;
            log("step", i + 1, JSON.stringify(s));
            if ("run" in s) {
                await fb.runCommand(s.run);
            } else if ("erase" in s) {
                await fb.runCommand(`erase:${s.erase}`);
            } else if ("flash" in s) {
                let blob = await storedFile(state.ready[s.file]);
                const piece = Math.min(MAX_CHUNK, Math.floor(limit / 4));
                if (await sparseHeader(blob)) {
                    const r = await rechunk(blob, piece);
                    if (r.split)
                        log(`  ${r.split} large chunk(s) split, ${r.chunks} chunks`);
                    blob = r.blob;
                } else if (blob.size > limit) {
                    log(`  raw image larger than the download size: sent as a sparse image`);
                    blob = sparseFromRaw(blob, piece);
                }
                bar.hidden = false;
                bar.value = 0;
                await fb.flashBlob(s.flash, blob, (p) => { bar.value = p; });
            } else if ("reboot" in s) {
                await fb.reboot(s.reboot, false);
            }
            item.className = "done";
        }
        bar.hidden = true;
        log("all steps done");
        for (const name of Object.values(state.ready))
            await removeStored(name);
        state.ready = {};
        $("done-text").textContent = state.plan.first_boot || "The phone restarts into Vera.";
        if (state.plan.password) {
            $("password-text").hidden = false;
            $("password-text").textContent = "";
            $("password-text").append("Until you choose your own passcode in setup, the password is ",
                el("code", { text: state.plan.password }), ".");
        }
        unlock("step-done");
    } catch (e) {
        const item = $(`plan-${i}`);
        if (item) item.className = "failed";
        bar.hidden = true;
        const msg = e && e.message ? e.message : String(e);
        log(`step ${i + 1} failed: ${msg}`);
        status.append(note("bad", `Step ${i + 1} failed: ${msg}. The phone is still in fastboot mode and nothing after this step was changed. `,
            "Check the cable, connect again in step 4 and press Install to start over. The log below has the details."));
        $("log-box").open = true;
        $("install").disabled = false;
    } finally {
        window.removeEventListener("beforeunload", leave);
        if (wake) wake.release().catch(() => {});
        state.busy = false;
    }
}

// ---- wiring ---------------------------------------------------------------------------------
function init() {
    const problems = supportProblems();
    if (problems.length) {
        $("no-usb").hidden = false;
        document.querySelectorAll(".step").forEach((s) => s.classList.add("locked"));
        log("unsupported:", problems.join(", "));
        return;
    }
    setDebugLevel(1);
    $("phone").addEventListener("change", choosePhone);
    $("ok-unlocked").addEventListener("change", readyChanged);
    $("ok-erase").addEventListener("change", readyChanged);
    const drop = $("drop"), input = $("file-input");
    drop.addEventListener("click", () => input.click());
    drop.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); input.click(); } });
    input.addEventListener("change", () => { addFiles([...input.files]); input.value = ""; });
    drop.addEventListener("dragover", (e) => { e.preventDefault(); drop.classList.add("over"); });
    drop.addEventListener("dragleave", () => drop.classList.remove("over"));
    drop.addEventListener("drop", (e) => { e.preventDefault(); drop.classList.remove("over"); addFiles([...e.dataTransfer.files]); });
    $("connect").addEventListener("click", connect);
    $("ok-go").addEventListener("change", () => { $("install").disabled = !$("ok-go").checked; });
    $("install").disabled = true;
    $("install").addEventListener("click", install);
    loadPhones();
}

init();
