# Website and web installer

The project website, https://v3ai.github.io/tessera/, is built from `site/` and deployed to
GitHub Pages. It has a landing page (features, screenshots, the phone list from
`packaging/devices/devices.yaml`) and `flash.html`, an installer that flashes a release onto a
phone from the browser over USB, with no tools to install.

## How the installer works

1. **Phone.** The phones with an install plan in `packaging/devices/flash.json` are offered.
   Today that is the Fairphone 4. A plan is data: the files of a release, then the fastboot
   steps (`set_active`, `erase`, `flash <partition> <file>`, `reboot`) that
   `docs/INSTALL-FP4.md` gives for the command line.
2. **Before you start.** The phone needs an unlocked bootloader; the user confirms that, and
   that the phone will be erased.
3. **Files.** The page finds the newest release with the phone's images through the GitHub API
   and links them. The user downloads them and drops them on the page. (GitHub's file downloads
   can't be read by a web page from another site, so the page can't fetch them itself.) Each
   file is checked against the size and SHA-256 the release publishes, and unpacked from
   Zstandard into the browser's private storage (OPFS), in a worker, a piece at a time: the
   multi-gigabyte image is never held in memory.
4. **Connect.** WebUSB to the phone in fastboot mode. The page reads `product` and `unlocked`
   and stops at a locked bootloader. If the phone is not the expected model, or it doesn't say
   whether it is unlocked, the page asks for a confirmation first.
5. **Install.** The plan's steps run in order, with [fastboot.js](../site/vendor/README.md).
   Sparse images are sent in pieces; RAW chunks larger than 64 MiB (or a quarter of the
   bootloader's download size) are split first (`site/js/sparse.js`), so no piece is too
   large for the bootloader. The screen is kept on and leaving the page asks first.
6. **Done.** The phone reboots into Vera; the unpacked files are deleted.

Requirements: Chrome, Edge or another Chromium browser on a computer (WebUSB; Firefox and
Safari don't have it), a data USB cable, and a few GB of free disk space for the unpacked
images. Linux needs udev rules that give the user access to fastboot devices (the `android-udev`
or `android-sdk-platform-tools-common` package); Windows needs the fastboot (WinUSB) driver.

## Adding a phone

Add an entry to `packaging/devices/flash.json` under `devices`, keyed by the pmbootstrap
device name. `scripts/site-build.py --check` (ctest `site.build`) validates it: the phone must
get release images (A/B family in `devices.yaml`, aarch64), every step must be one fastboot
command of at most 64 bytes, every file must be used, and the guide must exist. Then try the
plan on a real phone before merging: a wrong plan can leave a phone that only starts into
fastboot mode (recoverable, but not friendly).

## Building and testing

```sh
python3 scripts/site-build.py --check          # data and plans (ctest site.build)
python3 scripts/site-build.py --out /tmp/site  # the site, without the apk repository
python3 -m http.server -d /tmp/site 8000       # http://localhost:8000 (WebUSB works on localhost)
scripts/test.sh -L site                        # also site.js: the JS in QJSEngine (tst_sitejs)
```

`site.js` runs `sha256.js`, `sparse.js`, `release.js` and the vendored Zstandard decoder
against reference implementations (QCryptographicHash, the `zstd` tool, an expanded sparse
image). The USB and browser storage parts only run in a browser.

## Deployment

`.github/workflows/pages.yml` deploys the site on pushes to main that touch it, copying the live
apk repository (`apk/`) into the new deploy. On a release, `images.yml` deploys the new apk
repository together with the site. Both use the `pages` concurrency group (docs/RELEASING.md).

Third-party code is vendored in `site/vendor/` with its licence and source hashes
(`site/vendor/README.md`).
