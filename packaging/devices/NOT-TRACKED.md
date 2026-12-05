## Not tracked

These phones were on the porting list but are not entries in `devices.yaml`: they are not feasible
(family F) and will never get a profile or an image, and the project's name rule (AGENTS.md, Legal;
`legal.names`) keeps their maker's product names out of code and data files. Documented here only.

| Phone | Why not |
|---|---|
| Apple iPhone X (A11) | No usable Linux port: checkm8 boots only a framebuffer demo; no display, touch, GPU, modem or power-management drivers. |
| Apple iPhone 7 (A10) | pmOS `device-apple-iphone7` is archived; the generic `device-apple-idevice` (testing) boots to a simple framebuffer via pongoOS/checkm8 with no GPU (PowerVR, no Mesa driver), modem or reliable touch. Demo at best. |
