#!/usr/bin/env python3
"""Build the project website (GitHub Pages) into one directory.

  scripts/site-build.py --out DIR [--apt DIR | --mirror-apt URL] [--check]

Copies site/ to DIR and adds what the pages read at run time:
  data/devices.json  the phones of packaging/devices/devices.yaml (name, maker, chip, family,
                     status, tier) and, for those the release builds an image for, the image
                     name (the "image" key, selected like scripts/devices-matrix.py)
  data/flash.json    packaging/devices/flash.json, checked (web installer plans and the notes
                     for phones installed another way)
  img/               the screenshots and logo the pages use (docs/screens, packaging/branding)

GitHub Pages replaces the whole site on every deploy, and the signed apt repository lives at
<site>/apt (packaging/apt/publish.sh). So every deploy carries it:
  --apt DIR          a repository publish.sh just wrote (the release workflow)
  --mirror-apt URL   copy the live one (URL = the repository, e.g. https://v3ai.github.io/tessera/apt):
                     dists/resolute/InRelease, the lists it names (also by hash), every package they
                     list, the public key and index.html. A missing repository (404) is skipped
                     with a warning.
--check validates only (no --out needed): ctest site.build.
Exit status 1 on invalid data.
"""
import argparse
import importlib.util
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Images the pages show, copied from where the project keeps them.
IMAGES = {
    "docs/screens/phones.png": "img/phones.png",
    "docs/screens/shell-home.png": "img/shell-home.png",
    "docs/screens/shell-lock.png": "img/shell-lock.png",
    "docs/screens/shell-controlcenter.png": "img/shell-controlcenter.png",
    "packaging/branding/vera-logo.svg": "img/vera-logo.svg",
    "packaging/branding/vera-logo-text.svg": "img/vera-logo-text.svg",
}
STEP_KINDS = ("run", "erase", "flash", "reboot")


def matrix_module():
    spec = importlib.util.spec_from_file_location("devices_matrix", ROOT / "scripts" / "devices-matrix.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def devices_json():
    m = matrix_module()
    with open(ROOT / "packaging/devices/devices.yaml") as f:
        doc = m.load(f)
    out = []
    for e in m.entries(doc):
        fam = str(e.get("family", "")).strip().upper()[:1]
        status = str(e.get("status", "")).lower()
        out.append({
            "id": e.get("id"),
            "name": e.get("name") or e.get("id"),
            "vendor": e.get("vendor") or "",
            "soc": e.get("soc") or "",
            "family": fam,
            "status": status or "planned",
            "tier": e.get("tier") or e.get("tier_guess") or "",
            "image": m.image_of(e),
        })
    out.sort(key=lambda d: (d["vendor"].lower(), d["name"].lower()))
    return out


def check_flash(flash, devices):
    errors = []
    images = {d["image"] for d in devices if d["image"]}
    plans = flash.get("devices")
    if not isinstance(plans, dict) or not plans:
        return ["flash.json: no devices"]
    for dev, p in plans.items():
        where = f"flash.json {dev}"
        if dev not in images:
            errors.append(f"{where}: no release image is built for it (devices.yaml / devices-matrix.py)")
        if p.get("method") != "fastboot":
            errors.append(f"{where}: method must be fastboot")
        files = p.get("files")
        if not isinstance(files, dict) or not files:
            errors.append(f"{where}: no files")
            files = {}
        for role, name in files.items():
            if "{version}" not in name or not name.endswith(".zst"):
                errors.append(f"{where}: file {role} must name a release asset with {{version}} (.zst)")
        steps = p.get("steps")
        if not isinstance(steps, list) or not steps:
            errors.append(f"{where}: no steps")
            steps = []
        used = set()
        for i, s in enumerate(steps):
            kinds = [k for k in STEP_KINDS if k in s]
            if len(kinds) != 1:
                errors.append(f"{where}: step {i + 1} needs exactly one of {', '.join(STEP_KINDS)}")
                continue
            k = kinds[0]
            v = s[k]
            if not isinstance(v, str) or len(k) + 1 + len(v) > 64 or "\n" in v:
                errors.append(f"{where}: step {i + 1}: bad value")
            if k == "flash":
                if s.get("file") not in files:
                    errors.append(f"{where}: step {i + 1} flashes unknown file {s.get('file')!r}")
                used.add(s.get("file"))
        for role in files:
            if role not in used:
                errors.append(f"{where}: file {role} is never flashed")
        if not isinstance(p.get("product", []), list):
            errors.append(f"{where}: product must be a list")
        if not isinstance(p.get("tested", False), bool):
            errors.append(f"{where}: tested must be true or false")
        guide = p.get("guide")
        if guide and not (ROOT / guide).exists():
            errors.append(f"{where}: guide {guide} does not exist")
    manual = flash.get("manual", {})
    if not isinstance(manual, dict):
        return errors + ["flash.json manual: must map devices to notes"]
    for dev, how in manual.items():
        where = f"flash.json manual {dev}"
        if dev not in images:
            errors.append(f"{where}: no release image is built for it (devices.yaml / devices-matrix.py)")
        if dev in plans:
            errors.append(f"{where}: also has a web install plan")
        if not isinstance(how, str) or not how.strip():
            errors.append(f"{where}: needs a note")
    return errors


RUN_ID = str(int(time.time()))
SUITE = "resolute"


def fetch(url):
    # A fresh query string per run: the Pages CDN caches for ~10 minutes, and a stale
    # package list copied into a new deploy would roll phones' updates back.
    url = f"{url}?fresh={RUN_ID}"
    req = urllib.request.Request(url, headers={"User-Agent": "site-build", "Cache-Control": "no-cache"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def release_files(inrelease):
    """The files an InRelease lists: {path below dists/<suite>: {algorithm: hex}}."""
    files, algo = {}, None
    for line in inrelease.decode().splitlines():
        if line.startswith("-----BEGIN PGP SIGNATURE"):
            break
        if line.endswith(":") and not line.startswith(" "):
            algo = {"SHA256:": "sha256", "SHA512:": "sha512"}.get(line)
        elif line.startswith(" ") and algo:
            digest, _size, path = line.split()
            files.setdefault(path, {})[algo] = digest
    return files


def package_files(packages):
    return [line[len("Filename: "):] for line in packages.decode().splitlines() if line.startswith("Filename: ")]


def mirror_apt(url, dest):
    url = url.rstrip("/")
    dists = f"dists/{SUITE}"
    try:
        inrelease = fetch(f"{url}/{dists}/InRelease")
    except urllib.error.HTTPError as err:
        if err.code == 404:
            print(f"site-build: warning: no apt repository at {url} yet, the site goes up without one", file=sys.stderr)
            return False
        raise

    def put(path, data):
        (dest / path).parent.mkdir(parents=True, exist_ok=True)
        (dest / path).write_bytes(data)

    put(f"{dists}/InRelease", inrelease)
    for extra in (f"{dists}/Release", f"{dists}/Release.gpg", "vera-archive-keyring.asc", "index.html"):
        try:
            put(extra, fetch(f"{url}/{extra}"))
        except urllib.error.HTTPError:
            pass
    packages = None
    for path, sums in release_files(inrelease).items():
        data = fetch(f"{url}/{dists}/{path}")
        for algo, digest in sums.items():
            if getattr(hashlib, algo)(data).hexdigest() != digest:
                raise SystemExit(f"site-build: {path} of {url} does not match its InRelease")
            # Acquire-By-Hash: phones may ask for the list by its checksum.
            by_hash = Path(path).parent / "by-hash" / algo.upper() / digest
            put(f"{dists}/{by_hash}", data)
        put(f"{dists}/{path}", data)
        if path.endswith("/Packages"):
            packages = data
    names = package_files(packages or b"")
    for n in names:
        put(n, fetch(f"{url}/{n}"))
    print(f"site-build: mirrored {len(names)} packages from {url}")
    return True


def use_release(out, tree, tag):
    """The pages describe what can be downloaded: data/ and the links to docs/ come from the release."""
    with tempfile.TemporaryDirectory() as tmp:
        built = Path(tmp) / "site"
        subprocess.run([sys.executable, str(tree / "scripts/site-build.py"), "--out", str(built)], check=True)
        for name in ("devices.json", "flash.json"):
            shutil.copy2(built / "data" / name, out / "data" / name)
    for page in [*out.glob("*.html"), *out.glob("js/*.js")]:
        text = page.read_text()
        page.write_text(text.replace("/blob/main/", f"/blob/{tag}/"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--apt", help="apt repository directory to include as apt/")
    g.add_argument("--mirror-apt", help="URL of the live apt repository to copy into apt/")
    ap.add_argument("--release", nargs=2, metavar=("DIR", "TAG"),
                    help="source tree of the release people download: the phones, the install steps "
                         "and the guides the pages link to are that release's, not this tree's")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if not a.out and not a.check:
        ap.error("--out is required (or --check)")

    devices = devices_json()
    with open(ROOT / "packaging/devices/flash.json") as f:
        flash = json.load(f)
    errors = check_flash(flash, devices)
    for src in IMAGES:
        if not (ROOT / src).exists():
            errors.append(f"missing {src}")
    for page in ("index.html", "flash.html"):
        if not (ROOT / "site" / page).exists():
            errors.append(f"missing site/{page}")
    if errors:
        for e in errors:
            print(f"site-build: {e}", file=sys.stderr)
        return 1
    plans = {k: v for k, v in flash["devices"].items()}
    manual = flash.get("manual", {})
    if a.check and not a.out:
        print(f"site-build: ok ({len(devices)} phones, {sum(1 for d in devices if d['image'])} with images, "
              f"{len(plans)} web install plans, {len(manual)} manual install notes)")
        return 0

    out = Path(a.out)
    if out.exists():
        shutil.rmtree(out)
    shutil.copytree(ROOT / "site", out, ignore=shutil.ignore_patterns("*.md", "tests"))
    (out / "data").mkdir(exist_ok=True)
    (out / "data/devices.json").write_text(json.dumps({"devices": devices}, indent=1) + "\n")
    (out / "data/flash.json").write_text(json.dumps({"devices": plans, "manual": manual}, indent=1) + "\n")
    if a.release:
        use_release(out, Path(a.release[0]), a.release[1])
    for src, dst in IMAGES.items():
        (out / dst).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / src, out / dst)
    # Pages runs Jekyll unless told not to; the site is plain files.
    (out / ".nojekyll").write_text("")
    if a.apt:
        shutil.copytree(a.apt, out / "apt")
    elif a.mirror_apt:
        with tempfile.TemporaryDirectory() as tmp:
            if mirror_apt(a.mirror_apt, Path(tmp)):
                shutil.copytree(tmp, out / "apt")
    print(f"site-build: wrote {out} ({len(devices)} phones, {len(plans)} web install plans)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
