# Releasing Vera

One tag builds the packages once, an image for every supported device, and a signed apk
repository that phones already running Vera update from without reflashing.

```
git tag vX.Y.Z && git push origin vX.Y.Z
  -> .github/workflows/images.yml
       matrix      device list (packaging/devices/devices.yaml: family A+B, status != unsupported,
                   aarch64: the packages are built for aarch64 only, armv7 phones wait)
       packages    pmbootstrap build of tessera, postmarketos-ui-tessera, sherpa-onnx, ...
                   on the native arm64 runner (ctest runs natively, no QEMU), signed with VERA_APK_KEY
       images      one job per device: pmbootstrap install + export -> vera-X.Y.Z-<device>.img.zst
       release     attaches every image that built + SHA256SUMS to the GitHub release (a device
                   whose image fails is left out and named in the run, it does not stop the release)
       repo        signs the apk index and deploys it to GitHub Pages, together with the
                   website (site/, scripts/site-build.py)

  -> .github/workflows/pages.yml (push to main touching site/, devices, screens, branding)
       site        rebuilds the website and deploys it with a copy of the live apk/ repository
```

A Pages deploy replaces the whole site, so the website and the apk repository always go up
together; both jobs share the `pages` concurrency group, so one deploy never undoes another.

## One-time setup

1. **Signing key.** `packaging/pmos/gen-apk-key.sh` writes `~/.config/vera-apk/vera-release.rsa`
   (private) and `vera-release.rsa.pub`. Add the private key as the repository secret
   `VERA_APK_KEY` (`gh secret set VERA_APK_KEY < ~/.config/vera-apk/vera-release.rsa`) and keep a
   backup offline. Never commit it. The public key is committed as
   `packaging/pmos/postmarketos-ui-tessera/vera-release.rsa.pub`; the UI package installs it to
   `/etc/apk/keys/`. Losing or rotating the key means every phone needs the new public key
   (ship it in a package signed with the old key first).
2. **GitHub Pages.** Settings > Pages > Source: **GitHub Actions**. The website is served at
   `https://<owner>.github.io/<repo>/` (docs/WEB-INSTALLER.md), the repository at
   `https://<owner>.github.io/<repo>/apk` (set once as `_repo_url` in
   `packaging/pmos/postmarketos-ui-tessera/APKBUILD`; change it there if the repo moves).
   Settings > Environments > github-pages > Deployment branches and tags: allow `main` **and
   tags matching `v*`**. GitHub's default is main only, which rejects the release's repo job
   ("Tag vX.Y.Z is not allowed to deploy to github-pages").
3. Free arm64 runners (`ubuntu-24.04-arm`) are free for public repositories; a private
   repository pays per minute.

## Cutting a release

1. Version: `project(tessera VERSION x.y.z)` in `CMakeLists.txt`, `pkgver` in
   `packaging/pmos/tessera/APKBUILD` and `packaging/pmos/postmarketos-ui-tessera/APKBUILD`
   (`build-local.sh` refuses a mismatch), `pkgrel=0`. apk only upgrades to a higher version, so
   a release that must reach installed phones needs a new `pkgver` or `pkgrel`.
2. Merge, tag `vX.Y.Z`, push the tag. Watch the `images` run. About 1 h for packages, then the
   image jobs run in parallel (each 20-60 min; the arm64 runner has a 6 h job limit).
3. The release has `vera-X.Y.Z-<device>.img.zst` (root file system), `...-<device>-boot.img.zst`
   (where the device has a separate boot image), `...-lk2nd.img.zst` (generic Qualcomm images) and
   `SHA256SUMS`. Each asset is kept under 1.9 GB; an image that compresses larger is split into
   `*.zst.part-00`, `-01`, ... (join with `cat x.zst.part-* | zstd -d > x.img`). Artifact size
   budget: about 0.8-1.4 GB per image.
4. Check one image on a phone (below) before announcing.

Manual run without a tag: Actions > images > Run workflow, with a space separated device list
(`fairphone-fp4 pine64-pinephonepro`; empty = all) and optionally "publish_repo". Images are
workflow artifacts (14 days), not a release.

## Updating phones without reflashing

Images ship `/etc/apk/repositories.d/vera.list` (the Pages URL) and the public key. On the phone:

```
sudo apk update && sudo apk upgrade
```

pulls the new `tessera*`, `postmarketos-ui-tessera*` and `sherpa-onnx*` packages. The repository
holds only the newest version of each Vera package (Pages replaces the whole site on each
deploy; it is limited to 1 GB, and `publish-repo.sh` warns near it); dependencies come from the
postmarketOS mirrors. Phones flashed before this existed add it once:

```
echo https://<owner>.github.io/<repo>/apk | sudo tee /etc/apk/repositories.d/vera.list
sudo wget -O /etc/apk/keys/vera-release.rsa.pub https://<owner>.github.io/<repo>/apk/vera-release.rsa.pub
```

Why Pages and not release assets: apk needs `<url>/<arch>/APKINDEX.tar.gz`, a directory layout;
release assets are a flat list. Why sign the packages when they are built (not at publish
time): the build signs with `VERA_APK_KEY` (config_abuild of the pmbootstrap work dir), so the
index signature and the package signatures come from the same key; `publish-repo.sh` verifies
that before it signs the index.

## Adding a device

1. Add it to `packaging/devices/devices.yaml` with its family (A: own pmOS device package, B:
   generic SoC image such as `device-qcom-msm8916` - the pmbootstrap device is the package name
   without `device-`), `status`, and `ram_gb`/`ram_mb` if known (below 2 GB picks the lite tier).
   `scripts/devices-matrix.py --list --arch aarch64` shows what CI will build.
2. Only if it needs something special, add `packaging/pmos/images/<device>.env` (see
   `default.env`): `TIER` (lite = no face unlock / voice stack, via `install --no-recommends`),
   `KERNEL` (kernel flavour), `PROVIDERS`, `ADD` (extra packages), `EXTRA_SPACE`,
   `INSTALL_OPTS`. Quirks are data; the build scripts and packages have no per-device code.
3. Run the workflow for just that device (workflow_dispatch) and test the image.

## Testing one image locally

```
# packages once (about 1 h under QEMU, 20 min native), then any number of devices:
packaging/pmos/build-images.sh --dry-run pine64-pinephonepro       # show the plan only
packaging/pmos/build-images.sh pine64-pinephonepro qcom-msm8916     # build + install + export
packaging/pmos/build-images.sh --skip-build -j 2 fairphone-fp4 ...  # reuse packages already built
```

Results are in `out/<device>/` (`vera-<ver>-<device>.img.zst`, `SHA256SUMS`, `build.log`).
Decompress and flash as in `docs/INSTALL-FP4.md` (fastboot) or write the image to an SD card
for devices that boot from one. `build-images.sh -h` lists the options. Each device gets its own
pmbootstrap config and work dir under `~/.cache/vera-images/<device>` (the packages are
hard-linked from the default work dir, no copy); the default work dir is never touched and
`pmbootstrap shutdown` is never run (it would unregister the shared QEMU binfmt handler).
`packaging/pmos/publish-repo.sh --packages DIR --out repo/` builds the signed repository
locally (needs docker/podman, or Alpine, and the key in `VERA_APK_KEY_FILE`).

## Not verified yet

The workflows have only been parsed, never run on GitHub; the arm64 runner's disk size, the
pmaports clone, the key hand-over to the build chroot, the Pages deployment, and the
`ubuntu:26.04` container in `ci.yml` are the likeliest places for a first-run fix.
