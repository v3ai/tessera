# Supported and planned devices

Generated from `packaging/devices/devices.yaml` by `scripts/devices-table.py`; do not edit by hand.
Image is the pmbootstrap device to build (generic SoC image for family B); Profile is the bundled device profile. All entries are status `planned`. Tier is a guess: full = modern GPU and 4 GB or more, lite = weak GPU or 1-3 GB, minimal = software rendering.

Families:

- **A**: own pmOS device package
- **B**: pmOS generic SoC image
- **C**: archived in pmOS
- **D**: Halium-only / no pmOS package
- **E**: mainline, non-pmOS
- **F**: not feasible

| Name | Family | Tier | pmOS package | Image | Profile | Status | Confidence |
|---|---|---|---|---|---|---|---|
| Fairphone (Gen. 6) | A | full | `device-fairphone-fp6` (testing) | `fairphone-fp6` | `fairphone-fp6` | planned | medium |
| Fairphone 2 | A | lite | `device-fairphone-fp2` (testing) | `fairphone-fp2` | `fairphone-fp2` | planned | high |
| Fairphone 4 | A | full | `device-fairphone-fp4` (community) | `fairphone-fp4` | `fairphone-fp4` | planned | high |
| Fairphone 5 | A | full | `device-fairphone-fp5` (testing) | `fairphone-fp5` | `fairphone-fp5` | planned | high |
| Google Pixel 3a | A | full | `device-google-sargo` (community) | `google-sargo` | `google-sargo` | planned | high |
| Google Pixel 3a XL | A | full | `device-google-bonito` (community) | `google-bonito` | `google-bonito` | planned | medium |
| Jolla C2 Community Phone | A | lite | `device-jolla-c2` (testing) | `jolla-c2` | `jolla-c2` | planned | medium |
| LG G7 ThinQ | A | full | `device-lg-judyln` (testing) | `lg-judyln` | `lg-judyln` | planned | medium |
| LG Nexus 5 | A | lite | `device-lg-hammerhead` (testing) | `lg-hammerhead` | `lg-hammerhead` | planned | high |
| OnePlus 6 | A | full | `device-oneplus-enchilada` (community) | `oneplus-enchilada` | `oneplus-enchilada` | planned | high |
| OnePlus 6T | A | full | `device-oneplus-fajita` (community) | `oneplus-fajita` | `oneplus-fajita` | planned | high |
| OnePlus Nord N100 | A | lite | `device-oneplus-billie2` (testing) | `oneplus-billie2` | `oneplus-billie2` | planned | medium |
| PINE64 PinePhone | A | lite | `device-pine64-pinephone` (testing) | `pine64-pinephone` | `pine64-pinephone` | planned | high |
| PINE64 PinePhone Pro | A | lite | `device-pine64-pinephonepro` (community) | `pine64-pinephonepro` | `pine64-pinephonepro` | planned | high |
| Purism Librem 5 | A | lite | `device-purism-librem5` (community) | `purism-librem5` | `purism-librem5` | planned | high |
| Purism Librem 5 USA | A | lite | `device-purism-librem5` (community) | `purism-librem5` | `purism-librem5-usa` | planned | medium |
| SHIFTPHONE SHIFT6mq | A | full | `device-shift-axolotl` (community) | `shift-axolotl` | `shift-axolotl` | planned | high |
| Sony Xperia XA2 | A | lite | `device-sony-pioneer` (testing) | `sony-pioneer` | `sony-pioneer` | planned | high |
| Xiaomi Poco F1 | A | full | `device-xiaomi-beryllium` (community) | `xiaomi-beryllium` | `xiaomi-beryllium` | planned | high |
| Xiaomi Redmi Note 9 Pro | A | full | `device-xiaomi-miatoll` (testing) | `xiaomi-miatoll` | `xiaomi-miatoll-joyeuse` | planned | medium |
| Xiaomi Redmi Note 9S | A | full | `device-xiaomi-miatoll` (testing) | `xiaomi-miatoll` | `xiaomi-miatoll-curtana` | planned | medium |
| Alcatel Idol 3 | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `alcatel-idol3` | planned | medium |
| BQ Aquaris X5 | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `bq-paella` | planned | medium |
| Motorola Moto G4 Play | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `motorola-harpia` | planned | medium |
| Motorola Moto G5 Plus | B | lite | `device-qcom-msm8953` (community) | `qcom-msm8953` | `motorola-potter` | planned | medium |
| Motorola Moto G5S Plus | B | lite | none | none | `motorola-sanders` | planned | low |
| Samsung Galaxy A3 (2015) | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `samsung-a3` | planned | medium |
| Samsung Galaxy A5 (2015) | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `samsung-a5` | planned | medium |
| Samsung Galaxy Grand Max | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `samsung-grandmax` | planned | low |
| Samsung Galaxy J5 (2015) | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `samsung-j5` | planned | medium |
| Wileyfox Swift | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `wileyfox-crackling` | planned | medium |
| Xiaomi Mi A1 | B | lite | `device-qcom-msm8953` (community) | `qcom-msm8953` | `xiaomi-tissot` | planned | high |
| Xiaomi Poco X3 | B | full | `device-qcom-sm7150` (community) | none | `xiaomi-karna` | planned | medium |
| Xiaomi Poco X3 NFC | B | full | `device-qcom-sm7150` (community) | `qcom-sm7150` | `xiaomi-surya` | planned | medium |
| Xiaomi Redmi 2 | B | lite | `device-qcom-msm8916` (testing) | `qcom-msm8916` | `xiaomi-wt88047` | planned | medium |
| Xiaomi Redmi 5 Plus | B | lite | `device-qcom-msm8953` (community) | `qcom-msm8953` | `xiaomi-vince` | planned | high |
| Xiaomi Redmi Note 4 | B | lite | `device-qcom-msm8953` (community) | `qcom-msm8953` | `xiaomi-mido` | planned | medium |
| BQ Aquaris E5 | C | minimal | `device-bq-vegetahd` (archived) | none | - | planned | medium |
| F(x)tec Pro1 X | C | full | `device-fxtec-qx1050` (archived) | none | - | planned | medium |
| Gemini PDA | C | lite | `device-planet-geminipda` (archived) | none | - | planned | medium |
| Jolla Phone (2013) | C | minimal | `device-jolla-sbj` (archived) | none | - | planned | medium |
| Meizu PRO 5 | C | lite | `device-meizu-turbo` (archived) | none | - | planned | medium |
| Samsung Galaxy S5 | C | lite | `device-samsung-klte` (archived) | none | - | planned | medium |
| Sony Xperia X | C | lite | `device-sony-suzu` (archived) | none | - | planned | medium |
| Volla Phone 22 | C | lite | `device-volla-mimameid` (archived) | none | - | planned | medium |
| Xiaomi Mi Mix 2S | C | full | `device-xiaomi-polaris` (archived) | none | - | planned | high |
| Xiaomi Redmi 9 | C | lite | `device-xiaomi-lancelot` (archived) | none | - | planned | medium |
| Xiaomi Redmi 9 (NFC) | C | lite | none | none | - | planned | medium |
| Xiaomi Redmi Note 9 | C | lite | `device-xiaomi-merlin` (archived) | none | - | planned | medium |
| BQ Aquaris E4.5 | D | minimal | none | none | - | planned | medium |
| Cosmo Communicator | D | lite | none | none | - | planned | medium |
| F(x)tec Pro1 | D | full | none | none | - | planned | medium |
| FuriLabs FLX1 | D | full | none | none | - | planned | medium |
| FuriLabs FLX1s | D | full | none | none | - | planned | medium |
| Jolla Phone (2026) | D | full | none | none | - | planned | medium |
| Meizu MX4 | D | minimal | none | none | - | planned | medium |
| OnePlus Nord N10 5G | D | full | none | none | - | planned | medium |
| Planet Astro Slide 5G | D | full | none | none | - | planned | medium |
| Sony Xperia 10 | D | lite | none | none | - | planned | medium |
| Sony Xperia 10 II | D | full | none | none | - | planned | medium |
| Sony Xperia 10 III | D | full | none | none | - | planned | medium |
| Sony Xperia 10 IV | D | full | none | none | - | planned | medium |
| Sony Xperia 10 V | D | full | none | none | - | planned | medium |
| Void Phone VX1 | D | full | none | none | - | planned | medium |
| Volla Phone | D | lite | `device-gigaset-gs290` (testing) | none | - | planned | medium |
| Volla Phone Plinius | D | full | none | none | - | planned | medium |
| Volla Phone Quintus | D | full | none | none | - | planned | medium |
| Volla Phone X | D | lite | none | none | - | planned | medium |
| Volla Phone X23 | D | lite | none | none | - | planned | medium |
| Zinwa Q25 | D | unsupported | none | none | - | planned | medium |
| Liberux NEXX | E | full | none | none | - | planned | medium |
| Liberux NEXX Community | E | full | none | none | - | planned | low |
| Nokia N9 | F | unsupported | `device-nokia-n9` (archived) | none | - | planned | medium |
| Nokia N900 | F | unsupported | `device-nokia-n900` (community) | none | - | planned | high |
| Nokia N950 | F | unsupported | none | none | - | planned | medium |
| Openmoko Neo 1973 | F | unsupported | none | none | - | planned | medium |
| Openmoko Neo FreeRunner | F | unsupported | none | none | - | planned | medium |

## Not tracked

These phones were on the porting list but are not entries in `devices.yaml`: they are not feasible
(family F) and will never get a profile or an image, and the project's name rule (AGENTS.md, Legal;
`legal.names`) keeps their maker's product names out of code and data files. Documented here only.

| Phone | Why not |
|---|---|
| Apple iPhone X (A11) | No usable Linux port: checkm8 boots only a framebuffer demo; no display, touch, GPU, modem or power-management drivers. |
| Apple iPhone 7 (A10) | pmOS `device-apple-iphone7` is archived; the generic `device-apple-idevice` (testing) boots to a simple framebuffer via pongoOS/checkm8 with no GPU (PowerVR, no Mesa driver), modem or reliable touch. Demo at best. |
