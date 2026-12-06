# Vendored libraries

Copied unchanged from the npm registry, so the web installer works with no build step and loads
nothing from other sites. Update by replacing the file and these lines.

| File | Package | Source | License |
|------|---------|--------|---------|
| `fastboot.mjs` | android-fastboot 1.1.3 (`dist/fastboot.mjs`): fastboot over WebUSB | https://registry.npmjs.org/android-fastboot/-/android-fastboot-1.1.3.tgz (sha256 `1fc617a5602db3e65c503dd3e8822957c411d02086baba76f0688921291b71e7`), upstream github.com/kdrag0n/fastboot.js | MIT, `fastboot.LICENSE` |
| `fzstd.mjs` | fzstd 0.1.1 (`esm/index.mjs`): streaming Zstandard decoder | https://registry.npmjs.org/fzstd/-/fzstd-0.1.1.tgz (sha256 `5ed2ee2d3439067be211d0093292c708a831045372342c897437e5a4997c45c5`), upstream github.com/101arrowz/fzstd | MIT, `fzstd.LICENSE` |

File hashes as committed: `fastboot.mjs` `75460db5bd89d4929df3858848ad634f19a23fb5fad5dd2bf8fbe63847d5b3b5`,
`fzstd.mjs` `1a901fc5a58c349bbdb4f2aa1e688637ef56891ec58243a9f0cd863166b0d2a4`.

Neither makes network requests. `fastboot.mjs` bundles zip.js (only used by its factory-zip
flashing, which the installer does not call).
