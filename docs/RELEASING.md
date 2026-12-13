# Releasing Vera

One tag builds the packages and an image for every supported phone.

> **On hold (2026-12-13): the apt repository for Vera's own packages.** A phone gets a new Vera by
> flashing the new image, which erases it. `apt` on the phone updates Ubuntu's packages as usual.
> Everything below about the signing key, the `repo` job and updating without reflashing is written
> and waits for that decision; what it takes to turn it on is in `TODO.md`.

What is built from
what is in [OS-BASE.md](OS-BASE.md).

```
git tag vX.Y.Z && git push origin vX.Y.Z
  -> .github/workflows/images.yml
       plan        phones with an "image" in packaging/devices/devices.yaml; version
       kernel      packaging/kernel/*            (cached until its directory changes)
       parts       third-party packages in packaging/deb/ (cached likewise)
       tessera     Vera itself, with its tests, and tessera-phone
       image       one job per phone: its package from packaging/devices/<device>/, then
                   packaging/image/build-image.sh -> vera-X.Y.Z-<device>.img.zst and -boot.img.zst
       release     attaches every image that was built + SHA256SUMS to the GitHub release (a phone
                   whose image fails is left out and named in the run)
       repo        packaging/apt/publish.sh signs the apt repository; GitHub Pages gets it
                   together with the website. Only by hand (`publish_repo`) while on hold.

  -> .github/workflows/pages.yml (push to main touching site/, devices, screens, branding)
       site        rebuilds the website and deploys it with a copy of the live apt/ repository
```

All packages are built in `ubuntu:26.04` containers on GitHub's native arm64 runners. A Pages
deploy replaces the whole site, so the website and the repository always go up together; both
jobs share the `pages` concurrency group, so one deploy never undoes another.

## One-time setup

1. **Signing key.** `packaging/apt/gen-key.sh` writes `~/.config/vera-apt/vera-archive-key.asc`
   (private) and `vera-archive-keyring.asc` (public).
   - Private: `gh secret set VERA_APT_KEY < ~/.config/vera-apt/vera-archive-key.asc`, and keep a
     backup offline. Never commit it. Only the `repo` job sees the secret.
   - Public: commit it as `packaging/apt/vera-archive-keyring.asc`. The package
     `vera-archive-keyring` (taken out while on hold) installs it on the phones.

   A phone accepts updates only from this key. To replace it, first publish a release, signed with
   the old key, whose `vera-archive-keyring.asc` has both public keys
   (`cat old.asc new.asc` does not work: import both into a key ring and export them together).
   `publish.sh` compares the signing key with the first key in the file, so put the old one first
   for that release.
2. **GitHub Pages.** Settings > Pages > Source: **GitHub Actions**. The website is served at
   `https://<owner>.github.io/<repo>/` (docs/WEB-INSTALLER.md), the repository at
   `https://<owner>.github.io/<repo>/apt`. Phones have that address from
   `packaging/apt/vera.sources`; change it there if the repository moves.
   Settings > Environments > github-pages > Deployment branches and tags: allow `main` **and tags
   matching `v*`**. GitHub's default is main only, which rejects the release's repo job ("Tag
   vX.Y.Z is not allowed to deploy to github-pages").
3. arm64 runners (`ubuntu-24.04-arm`) are free for public repositories; a private repository pays
   per minute.

## Cutting a release

1. Set the version in `CMakeLists.txt`: `project(tessera VERSION x.y.z)`. Packages whose
   `version` file says `@PROJECT@` follow it; the run stops when the tag says something else.
   apt only installs higher versions, so for anything else that changed (a phone's package, the
   kernel, a third-party package) raise the revision in its own `version` file.
2. Run the workflow once without a tag (below) if packaging changed. It fills the caches too: a
   tag can use the caches of `main`, not those of other tags.
3. Commit, tag `vX.Y.Z`, push the tag and watch the `images` run.
4. The release has `vera-X.Y.Z-<device>.img.zst` (root file system, Android sparse image),
   `vera-X.Y.Z-<device>-boot.img.zst` (kernel, device tree and initramfs), the list of packages
   in the image (`.packages.txt`) and `SHA256SUMS`.
5. Check one image on a phone before announcing.

Run without a tag: Actions > images > Run workflow.

| Input | |
|---|---|
| `only` | `all`, or stop after `kernel`, `parts` or `tessera` (which takes the parts from the cache) |
| `devices` | phones to build images for, separated by spaces; empty: all |
| `publish_repo` | also publish the apt repository; needs all phones |

Such a build is numbered `X.Y.Z~git<date>.<commit>`, which sorts before the release X.Y.Z. Images
are artifacts of the run (14 days), not a release. Logs of failed jobs are artifacts too (`log-*`).

## Updating phones without reflashing (on hold)

The images have the repository, its key and a pin (`vera-archive-keyring`). On the phone:

```
sudo apt update && sudo apt full-upgrade
```

updates Ubuntu and Vera, the kernel included: `qcom-phone-utils` writes the new boot image. Use
`full-upgrade`, not `upgrade`: a new kernel is a new package, and `upgrade` would hold it back on
some versions of apt. Restart the phone after a new kernel or a new Vera.

The repository holds only the newest version of each package (Pages replaces the whole site on
each deploy, and a site may have 1 GB; `publish.sh` warns near it). Everything else comes from
`ports.ubuntu.com`. `vera-firmware-*` is not in the repository: a phone has it from its image.

Phones with a Vera image from before the move to Ubuntu (0.7.5 and older) cannot be updated this
way: they need the new image, which erases them.

## Trying it locally

The build scripts need root on Ubuntu 26.04 arm64, such as a privileged `ubuntu:26.04` container
on an arm64 computer:

```
packaging/deb/build.sh --out out/deb packaging/kernel/qcom-sm6350 \
    packaging/deb/{sherpa-onnx,libcamera,libssc,iio-sensor-proxy,xwayland-satellite,lpac} \
    packaging/deb/{tessera-voice-models,tessera-app-music,tessera,tessera-phone} \
    packaging/devices/fairphone-fp4
packaging/image/build-image.sh --debs out/deb fairphone-fp4      # -> out/image/fairphone-fp4/
```

`packaging/apt/publish.sh --debs out/deb --out out/apt --key FILE --pubkey FILE` runs anywhere
with `apt-utils` and `gpg`, as any user.

## Adding a phone

See "Adding a phone" in [OS-BASE.md](OS-BASE.md). Then run the workflow for that phone only and
try the image. Quirks are data: nothing in the build scripts knows a phone by name.
