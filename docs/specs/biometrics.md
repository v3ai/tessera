# Face unlock and passcode: functional spec

Status: clean-room spec, written for implementers who do not read the reference material. Every number
below is either a fact (taken from the reference platform's public guidance or behaviour, from a file on
this machine, or from a package index) or an engineering choice marked **(est.)**. Paths after "Fact:"
point at the evidence. All sizes are logical points on the Fairphone 4 profile (393 x 851 pt, status bar
44 pt) unless stated otherwise.

Scope:

- **A. Face unlock**: an opt-in, convenience-grade face match with the FP4's ordinary RGB front camera:
  engine, policy (when the passcode is still required), lock-screen states and motion, enrolment,
  Settings, privacy, power, mock mode, tests.
- **B. Passcode**: the numeric lock code, which stays the Unix account password checked through PAM:
  fixed-length entry that submits itself on the last digit (no OK key), an optional custom-length mode
  with an OK key, changing the code from Settings (which changes the account password), attempt delays,
  and every lock-screen state.

Out of scope: fingerprint (the FP4's side sensor through fprintd, lockscreen spec task SV-2, would be
the strong biometric on this phone and should be done too), authenticating inside apps, erase-after-N
attempts, remote lock, unlock with a paired watch.

Related specs: `docs/specs/lockscreen.md` (sections 3.1, 3.8, 4, 14, 15), `docs/specs/motion.md`,
`docs/specs/foundations.md`, `docs/specs/apps-system.md` (Settings), `docs/specs/apps-media.md`
(camera stack).

Sources consulted (reference side): the reference platform's design guidance on machine learning
(calibration, implicit feedback, limitations), on managing accounts and on privacy; a 2019 conference
session on designing machine-learning experiences, which walks through the reference face enrolment
(two scans, a ring of marks filled as progress, direction hints when progress stalls, a clear success
step, edit/remove in Settings) and its use of implicit feedback; one enrolment figure (ring of radial
tick marks around a round camera frame, cancel at top left, one primary button at the bottom). Unlock
policy numbers (48 h, 156 h, 4 h, 5 attempts) and passcode delay steps are the reference platform's
published security behaviour, stated as facts. Lock-screen behaviour of the reference (padlock that
opens on a match, "swipe up to open", previews revealed after a match) is described from observed
behaviour in our own words.

Contents

1. Overview and honesty
2. FP4 feasibility (facts and verdict)
3. Architecture
4. Passcode (B)
5. When the passcode is required (face policy)
6. Face engine
7. Lock screen with face unlock
8. Settings: Face Unlock & Passcode
9. Privacy, power and failure handling
10. Mock mode, tests and screenshots
11. Rejected or deferred
12. Device verification checklist
13. Implementation tasks

---

## 1. Overview and honesty

The user asked for two things: unlock by looking at the phone, and a passcode that opens the moment the
last correct digit is typed, without an OK key.

**Face unlock on the FP4 is a convenience feature, not a security feature.** The reference platform
projects an infrared dot pattern and reads depth; it states a false-accept chance of about one in a
million for a random person. The FP4 has only a visible-light front camera, so Tessera's match sees a
flat colour picture. A printed photo, a picture on another screen or a close relative may unlock it.
Therefore:

- Off by default. Turning it on needs the passcode, and the enrolment intro carries a plain warning
  (8.3) that the user must scroll past to continue.
- The passcode remains the root of trust. Face unlock only dismisses Tessera's lock screen; it never
  answers PAM (no login, no sudo, no SSH, no password change).
- An optional weak liveness check (blink, 6.6) defeats a still photo. It does not defeat a video.
- Strict fall-back rules (section 5) force the passcode regularly.

Design intent, in order: never lock the user out; never keep the camera on; never store a picture;
feel instant when it works; fail quietly and hand over to the passcode pad.

### 1.1 Threat comparison (for the Settings footer and the README)

| Attack | Passcode (6 digits) | Face, no liveness | Face + blink |
|---|---|---|---|
| Stranger picks up the phone | safe (delays, 4.6) | safe in most cases (threshold, 6.5) | safe in most cases |
| Printed or on-screen photo of the owner | n/a | **likely unlocks** | blocked (needs a blink) |
| Video of the owner blinking | n/a | **unlocks** | **unlocks** |
| Twin / close relative | n/a | **may unlock** | **may unlock** |
| Owner asleep | n/a | **may unlock** | blocked (eyes closed, no blink) |
| Process running as the user | can read nothing secret; can try codes through PAM | can read the face templates file | same |
| Offline attack on `/etc/shadow` (root or disk access) | a numeric code is weak offline | n/a | n/a |

---

## 2. FP4 feasibility (facts and verdict)

### 2.1 Facts

| Area | Fact | Evidence |
|---|---|---|
| Device / OS | FP4, "Nura edge" (pmOS based, ID_LIKE alpine), kernel 7.3.0 qcom-sm6350, Qt 6.12.0, libcamera 0.8.0, PipeWire 1.6.12, RAM 7.4 GB | `/home/rhett/.claude/jobs/14b0f4d7/tmp/diag/tessera-diag/SUMMARY.md` |
| CPU | two clusters: policy0 (6 little cores) max 1.8048 GHz, policy6 (2 big cores) max 2.208 GHz, schedutil. SM7225, Kryo 570 class (2 x A77-class + 6 x A55-class) | `.../tessera-diag/extra/cpufreq.txt` |
| Cameras | libcamera enumerates three sensors on `qcom-camss`: `imx582 0-001a`, `imx582 1-001a` and **`imx576 2-0010`** (pixel array defaulted to 2880 x 2156). The imx576 is the front sensor (est.: the only non-imx582 sensor; libcamera's Location property is not confirmed, the legacy driver reports no crop or properties) | `.../tessera-diag/apps/camera.log` lines 21-33 |
| ISP | software ISP (`softisp`), no tuning file for imx576 or imx582 ("uncalibrated.yaml"), grey-world white balance; libcamera is built with EGL/GLES (GPU debayer available) | camera.log lines 54-58; APKINDEX deps of `libcamera` (`so:libEGL.so.1 so:libGLESv2.so.2`) |
| Camera contention | a second process gets `Failed to setup link ... Resource busy` / `Device '/dev/video0' is busy` while the Camera app holds the sensor; the Camera app keeps streaming in the background and used ~50 % of one core through softisp | camera.log, SUMMARY.md "camera" section |
| QtMultimedia | the Qt 6.12 GStreamer backend opens `/dev/video0` with `v4l2src` (`S_FMT ... 8191x8191`), which cannot work on camss. **QtMultimedia is not a usable frame source for face unlock on this device**; use the libcamera C++ API directly | camera.log; SUMMARY.md cause 2 |
| libcamera dev | `libcamera-dev 0.8.0-r2` (pc:libcamera 0.8.0), `libcamera-tools` (`cam`, for the device check) in pmOS/Alpine edge | `$(pmbootstrap config work)/cache_apk_aarch64/APKINDEX.6517d1ba.tar.gz` (work dir `/home/rhett/.local/var/pmbootstrap`) |
| OpenCV | `opencv 4.13.0-r1` (Alpine edge community, same index), split per library: `libopencv_core` (inst 4.20 MB, needs openblas, onetbb, mesa-gl), `libopencv_imgproc` (4.47 MB), `libopencv_dnn` (6.59 MB), `libopencv_objdetect` (1.05 MB, needs calib3d + dnn), `libopencv_calib3d` (1.82 MB), `libopencv_features2d` (0.63 MB), `libopencv_flann` (0.45 MB); `opencv-dev` for building. `FaceDetectorYN` and `FaceRecognizerSF` live in objdetect | APKINDEX.6517d1ba (fields P, V, I, D) |
| New on-device disk | about 19 MB OpenCV libraries + `openblas` 10.9 MB (+ libgfortran) + models 38.9 MB = **about 70 MB**. `onetbb`, `mesa-gl`, `libcamera*` are already installed | `.../tessera-diag/system/apk-all.txt` |
| PAM / accounts | `linux-pam 1.7.3`; `shadow 4.20.4` (PAM-using `passwd`) installed; `/etc/pam.d/tessera` = `auth required pam_unix.so` + `account required pam_unix.so`; install password `147147` | `apk-all.txt`, `packaging/pam.d/tessera`, `docs/INSTALL-FP4.md` |
| Other candidates (not chosen) | `onnxruntime 1.30.0` (35.5 MB installed), `dlib 20.0` (testing, X11 deps), `fprintd 1.94.5` + `fprintd-pam` (for the fingerprint task) | APKINDEX.6517d1ba, APKINDEX.90c97a0e |
| Host | no `opencv4` and no `libcamera` pkg-config on the developer host; the engine must build optionally and every test must run without them | `pkg-config --modversion opencv4 libcamera` (not found) |

### 2.2 Models (OpenCV model zoo, mirrored on the Hugging Face hub)

| Role | File | Bytes | sha256 (LFS oid) | Licence | Input | Output |
|---|---|---|---|---|---|---|
| Face detector (YuNet) | `face_detection_yunet_2023mar.onnx` | 232,589 | `8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4` | MIT | any size (OpenCV infers on the given frame size; reference demo 320 x 320); detects faces of about 10..300 px | boxes + score + 5 landmarks (both eyes, nose tip, both mouth corners) |
| Face recogniser (SFace, MobileFaceNet trained with the SFace loss) | `face_recognition_sface_2021dec.onnx` | 38,696,353 | `0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79` | Apache-2.0 | 112 x 112 aligned crop (`alignCrop` with the 5 landmarks) | 128-float feature |
| (alternative) SFace int8 | `face_recognition_sface_2021dec_int8.onnx` | 9,896,933 | `2b0e941e6f16cc048c20aee0c8e31f569118f65d702914540f7bfdc14048d78a` | Apache-2.0 | same | same |
| (alternative) YuNet int8 | `face_detection_yunet_2023mar_int8.onnx` | 100,416 | `321aa5a6afabf7ecc46a3d06bfab2b579dc96eb5c3be7edd365fa04502ad9294` | MIT | same | same |

- Download: `https://huggingface.co/opencv/face_detection_yunet/resolve/<commit>/<file>` and
  `https://huggingface.co/opencv/face_recognition_sface/resolve/<commit>/<file>` (also `LICENSE` from
  each repo, which must be shipped). Pin `<commit>` to a full commit hash at packaging time (never
  `main`), verify the sha256 values above, and record abuild's sha512 sums. The same files exist in the
  `opencv/opencv_zoo` GitHub repository under `models/face_detection_yunet/` and
  `models/face_recognition_sface/` (git LFS).
- Model-zoo operating points: YuNet demo score threshold 0.9, NMS 0.3; SFace "same person" at cosine
  similarity >= **0.363** or L2 distance <= **1.128** (LFW-style balanced point). Reported accuracy: SFace
  0.9940 (fp32), 0.9932 (int8); YuNet WIDER Face AP 0.884 / 0.866 / 0.750 (easy / medium / hard).
- Tessera uses the **fp32 SFace** (int8 costs accuracy and OpenCV's int8 path is not faster on ARM in
  general, est.) and a **stricter unlock threshold** than 0.363 (6.5).

### 2.3 Cost and latency estimates

| Step | Estimate | Notes |
|---|---|---|
| Load both models (once per lock, not per wake) | 300-700 ms (est.) | done when the phone locks, not on wake |
| Camera acquire + configure + start (imx576, smallest mode) | 250-500 ms (est.) | started on the wake intent (power key press), in parallel with the display ramp |
| Auto-exposure settling | 3-6 frames, 100-200 ms (est.) | skip frames with mean luma outside 40..220 |
| YuNet on a 320 x 240 frame, one big core | 4-10 ms (est.) | |
| SFace on one 112 x 112 crop, one big core | 25-60 ms (est.) | |
| Frames needed | 2 agreeing frames out of 3 (6.5) | processing capped at 10 fps |
| **Wake to "matched"** | **target p50 <= 1.0 s, p90 <= 1.8 s (est.)** | reference feels near instant; this is the honest target on this hardware |
| CPU while scanning | about 0.5 big core for inference + softisp debayer (GPU or CPU) | at most 4-6 s per wake, then the camera is closed |
| Energy per scan | about 3-6 J (est., 3 s at 1-2 W) | negligible next to the lit display |
| Daemon memory with models loaded | 90-140 MB RSS (est.) | 7.4 GB RAM on device; models unloaded 30 s after unlock |

### 2.4 Verdict

**Feasible as an opt-in convenience feature, with one hardware unknown to clear first.** The software
side is available on pmOS edge: libcamera 0.8 with the front imx576 enumerated, OpenCV 4.13 with dnn and
objdetect, and permissively licensed models (MIT + Apache-2.0, about 39 MB). The CPU budget fits
comfortably. The unknowns are all on the camera side: nobody has streamed the front sensor through
libcamera on this phone yet (the only attempt went through QtMultimedia's broken v4l2 path while the
sensor was busy). Uncalibrated softisp colour may lower match scores, and recognition in dim light will
fail because there is no IR. Security is much weaker than the reference, so face unlock stays opt-in,
carries a warning, and keeps strict fall-back rules. Task SV-3 starts with the device check in section
12; if the front camera cannot stream through libcamera, ship part B (passcode) alone and keep face
unlock hidden (`FaceAuth.available = false`).

---

## 3. Architecture

### 3.1 Components

```
 Settings app (separate process, Tessera.Kit + QtDBus)
        |  session bus: org.tessera.Auth1  (passcode + face settings, enrolment)
        v
 tessera (compositor / shell process)
   modules/services:  PasscodeAuth  (PAM verify, delays, format, change via helper)
                      FaceAuth      (policy, scan orchestration, mock backend)
                      AuthService   (exports org.tessera.Auth1, tokens)
   modules/lockscreen: LockAuth (thin QML-facing wrapper, API kept), PasscodePad, LockScreen
        |  session bus: org.tessera.FaceEngine1  (only the Auth1 owner may call it)
        v
 tessera-faced (user daemon, D-Bus activated; built only when OpenCV + libcamera are found)
   libcamera front camera -> YuNet -> align -> SFace -> matcher / enrolment / blink
   templates: $XDG_DATA_HOME/tessera/face/templates.json (0600)
        |
 /usr/libexec/tessera/tessera-chauthtok (setuid root, ~200 lines C, PAM service tessera-passwd)
```

Why a separate daemon: OpenCV and libcamera would add about 100 MB and many threads to the compositor,
and a crash in either would end the session. The daemon is small to talk to, can be killed and
restarted, and frees its memory when idle. Policy stays in the shell because it depends on lock-screen
events and ShellState.

Why `PasscodeAuth` moves to services: Settings verifies and changes the code through the shell (D-Bus),
and services cannot depend on lockscreen (layering, AGENTS.md DAG). `LockAuth` keeps its QML API and
tests and forwards to `PasscodeAuth`.

### 3.2 Files

| File | Owner (writer) | Content | Mode |
|---|---|---|---|
| `<configDir>/settings.json` key `passcodeFormat` | services `PasscodeAuth` | `{"kind":"digits","length":6}`, `{"kind":"digits","length":4}` or `{"kind":"custom"}`; optional `"learned":true`. **Never the code** | 0600 (SettingsStore) |
| `<configDir>/settings.json` key `passcodeEnabled` | services | bool; migrated once from `lockscreen.conf [lock] passcode` (then that key is ignored) | 0600 |
| `<configDir>/settings.json` key `faceUnlock` | services | `{"enabled":bool,"requireBlink":bool,"openOnMatch":bool}` | 0600 |
| `$XDG_STATE_HOME/tessera/auth-state.json` (default `~/.local/state`) | services | lockout counter + end (boot id + CLOCK_BOOTTIME, moved from lockscreen.conf `[state]`), face policy clocks (5.2) | 0600, dir 0700 |
| `$XDG_DATA_HOME/tessera/face/templates.json` | tessera-faced | face templates (6.7) | 0600, dir 0700 |
| `/usr/share/tessera/face/*.onnx`, `LICENSE-*` | package `tessera-face` | models | 0644 |
| `/etc/pam.d/tessera` | package `tessera` | lock-screen verify (4.2) | 0644 |
| `/etc/pam.d/tessera-passwd` | package `tessera` | change code (4.5) | 0644 |
| `<configDir>/settings.json` key `passcode` (pbkdf2 record) | legacy: core `Passcode`, Settings `PasscodeStore`, setup | read only for migration (4.8); deleted after migration | |

### 3.3 `org.tessera.Auth1` (session bus, exported by the shell, object `/org/tessera/Auth1`)

All methods fail with `org.tessera.Auth1.Error.Locked` while `ShellState.locked` is true (Settings
cannot be in front then anyway). A **token** is a random 128-bit hex string returned by
`VerifyPasscode`. It is bound to the caller's unique bus name, valid for 300 s, and revoked when the
phone locks or the caller leaves the bus. Methods that lower security or touch biometric data need a
token.

| Method | Token | Behaviour |
|---|---|---|
| `GetState() -> a{sv}` | no | `passcodeEnabled` b, `passcodeKind` s (`digits`/`custom`), `passcodeLength` i (0 for custom), `formatKnown` b (false when assumed, 4.1), `backend` s (`pam`/`mock`/`unavailable`), `legacyRecord` b, `failedAttempts` i, `retryAfter` i (s), `faceAvailable` b, `faceEnrolled` b, `faceEnabled` b, `requireBlink` b, `openOnMatch` b, `faceNeedsReenrol` b. Signal `StateChanged(a{sv})` with the same map |
| `VerifyPasscode(s code) -> (b ok, s token, i retryAfter)` | no | same PAM check, same counters and delays as the lock screen (4.6). While delayed: `ok=false`, no PAM call |
| `ChangePasscode(s oldCode, s newCode, s kind) -> (b ok, s error)` | no (old code is the proof) | 4.5. `kind` is `digits` or `custom`; for `digits` the new code must be 4 or 6 digits. Errors: `wrongOld` (counts as a failed attempt), `delayed`, `invalidNew`, `rejected` (PAM refused the new password; PAM message in the log only), `helperMissing`, `system` |
| `SetPasscodeEnabled(s token, b on)` | yes, for both directions | turning off also turns face unlock off and deletes the templates (face needs a passcode) |
| `SetFaceOptions(s token, a{sv} opts)` | yes; except turning `enabled` off or `requireBlink` on, which need none | keys `enabled`, `requireBlink`, `openOnMatch`; enabling needs `faceEnrolled` and `passcodeEnabled` |
| `ResetFace(s token)` | yes | deletes templates, sets `enabled` false |
| `EnrolBegin(s token) -> u session` | yes | starts an enrolment; preview frames go to the caller only (3.4) |
| `EnrolBeginAlternate(s token) -> u session` | yes | Tessera extension (SV-4): enrols an alternate appearance (second template set); needs `faceEnrolled` |
| `EnrolNextScan(u session)`, `EnrolCancel(u session)`, `EnrolCommit(u session)` | session | proxied to the engine |
| Signals `EnrolProgress(u session, u scan, ay ticks72, s guidance, (dddd) faceBox)`, `EnrolPreview(u session, ay jpeg)`, `EnrolFinished(u session, b ok, s reason)` | | sent as **unicast** signals to the session owner only |

Errors (`org.tessera.Auth1.Error.*`): `Locked` (every method while locked), `NotAuthorized` (missing,
expired or foreign token; not the enrolment session's owner), `NotAllowed` (enabling face without a
passcode or enrolment, unknown option, alternate without enrolment), `Unavailable` (no engine / camera /
models), `Busy` (an enrolment runs). Clients treat `NotAuthorized` and any name containing `Token` as
"ask for the passcode again"; `EnrolFinished(session, false, "cancelled")` after `EnrolCancel` is a quiet
cancel. `EnrolProgress` guidance `scanComplete` marks a finished scan (all 72 ticks lit) and
`stall:<octant>` (0 = right, counter-clockwise) the emptiest octant of a stalled one.

### 3.4 `org.tessera.FaceEngine1` (session bus, tessera-faced, object `/org/tessera/FaceEngine1`)

The daemon accepts calls only from the unique name that owns `org.tessera.Auth1` (checked with
`GetNameOwner` per call; error `AccessDenied` otherwise). D-Bus activation file
`share/dbus-1/services/org.tessera.FaceEngine1.service` -> `/usr/libexec/tessera/tessera-faced`.

| Method / signal | Behaviour |
|---|---|
| `GetInfo() -> a{sv}` | `cameraFound` b, `cameraId` s, `modelsFound` b, `enrolled` b, `templates` i, `modelId` s, `needsReenrol` b, `version` s |
| `Prepare()` | load models now (async; `Prepared(b ok)` signal). Idempotent |
| `Release()` | unload models, close camera |
| `Scan(a{sv} opts) -> u id` | opts: `timeoutMs` (4000), `noFaceLimitMs` (2500), `maxCameraMs` (6000, hard cap), `requireBlink` b, `reason` s. A new Scan cancels the running one |
| `CancelScan(u id)` | closes the camera within 100 ms |
| signal `ScanState(u id, s state)` | `starting`, `searching`, `faceFound`, `awaitingBlink`, `matched`, `failed`, `noFace`, `tooDark`, `cameraBusy`, `cameraError`, `noModels`, `cancelled` |
| signal `ScanResult(u id, s result, d bestScore, b blinkSeen, i elapsedMs)` | final; `result` is one of the last eight states above |
| `EnrolBegin(s previewDest) -> u`, `EnrolNextScan(u)`, `EnrolCommit(u)`, `EnrolCancel(u)` | 6.8. `previewDest` = unique name that receives unicast preview frames |
| signals `EnrolProgress`, `EnrolPreview`, `EnrolFinished` | as in 3.3; Preview is unicast to `previewDest` |
| `DeleteTemplates()` | removes the file and overwrites the in-memory vectors with zeros |
| `EnrolBeginAlternate(s previewDest) -> u` | Tessera extension (SV-4): like `EnrolBegin`, for the alternate appearance; `GetInfo` reports it as `alternate` b |
| `AddAdaptive(u scanId) -> b` | Tessera extension (6.9): adds the near miss of scan `scanId` as an adaptive template; the shell calls it when the passcode follows that failed scan |

Lifecycle: activated on first call; the shell calls `Prepare()` when the phone locks (face enabled) and
`Release()` 30 s after an unlock; the daemon exits after 300 s with no models loaded and no call.

### 3.5 `FaceAuth` (QML singleton, `Tessera.Services`)

```
FaceAuth
  backend:          "mock" | "engine" | "unavailable"          (CONSTANT)
  available:        bool   engine + front camera + models present
  enrolled:         bool
  enabled:          bool   (setting)
  passcodeRequired: bool   (section 5)
  requireReason:    string "" | "boot" | "idle" | "passcodeAge" | "faceFailures" | "lockdown"
                           | "settings" | "model" | "lockout"
  allowed:          bool   enabled && enrolled && PasscodeAuth.passcodeSet && !passcodeRequired
  state:            enum FaceIdle, FaceScanning, FaceAwaitingBlink, FaceMatched, FaceFailed,
                         FaceNoFace, FaceTooDark, FaceCameraBusy, FaceError
  scanning:         bool   (FaceScanning or FaceAwaitingBlink)
  matched:          bool   state === FaceMatched && ShellState.locked
  failedAttempts:   int    consecutive failed attempts since the last unlock (0..5)
  requireBlink, openOnMatch: bool (settings)
  scan(reason)            "wake" | "tap" | "pad" | "event"; no-op unless allowed and locked and screenOn
  cancel()
  notePasscodeUnlock()    lockscreen calls after a correct passcode (clears face failures, policy clocks)
  noteUnlock(method)      "face" | "passcode" | "none"
  requirePasscode(reason)
  signal scanFinished(string result)
  // mock-only test hooks (writable, ignored by the engine backend):
  mockEnrolled, mockAvailable, mockResult ("match"|"nomatch"|"noface"|"dark"|"busy"|"hang"),
  mockLatencyMs (default 600), mockState (forces `state` for screenshots), mockRequireReason
  (forces `requireReason`), setClockForTesting(ms, bootId)
```

Enum value names carry the `Face` prefix so they can never shadow Item enums (AGENTS.md pitfall).

FaceAuth triggers scans itself: `ShellState.screenOn` false -> true while `locked` (reason `wake`;
reason `event` when the wake came through `requestWake` for a notification or call); and it cancels
on `screenOn` false, `locked` false, an incoming call (`Telephony`), or `ShellState.powerMenuOpen`
true (which also calls `requirePasscode("lockdown")`).

### 3.6 `PasscodeAuth` (C++ singleton, `Tessera.Services`)

Takes over from `LockAuth` (same semantics unless stated): `backend`, `passcodeSet`, `degraded`,
`kind` (`digits`/`custom`), `digits` (4 or 6; 6 when unknown), `formatKnown`, `variableLength`
(= kind is custom), `busy`, `failedAttempts`, `lockedOut`, `lockoutRemaining`, `lockoutScale` (test
hook), `verify(code)` -> `verified(ok)`, `changeCode(old, new, kind)` -> `changeFinished(ok, error)`,
`learnFormat(code)` (4.1), `reset()`, static `lockoutSecondsFor(n)`, static `pamConverse`,
`legacyRecord`. Mock: code `123456` in memory (changeable through `changeCode`).

`LockAuth` (lockscreen) keeps every property and invokable it has today and forwards them, so existing
lockscreen tests keep passing.

---

## 4. Passcode (B)

### 4.1 Format

| Kind | Entry | Submit | Dots |
|---|---|---|---|
| `digits`, length 6 (default) | numeric keypad | **automatically when the 6th digit is typed; no OK key** | 6 rings |
| `digits`, length 4 | numeric keypad | automatically on the 4th digit | 4 rings |
| `custom` (numeric, 4..32 digits) | numeric keypad | **OK key** | grows with input (min 4 shown) |

- The format is stored, never the code. Settings writes it when the user changes the code (4.5).
- **Unknown format (fresh install, nothing stored):** assume `digits` / 6. This matches the install
  password `147147` (`docs/INSTALL-FP4.md`). `formatKnown` is false.
- **Escape hatch while assumed:** after 2 consecutive wrong codes in assumed mode, the message line
  under the dots becomes the tappable text **"Passcode Options"** (accent colour, 44 pt hit area).
  Tapping it shows an action sheet: "4-Digit Numeric Code", "6-Digit Numeric Code", "Custom Numeric
  Code", "Cancel". The pad changes format for this session at once (dots re-layout with
  `Motion.snappy`). This covers a user who set another account password over SSH.
- **Learning:** after a correct code in assumed or session-chosen mode, `learnFormat` stores the format:
  length 4 or 6 -> `digits` with that length; any other digit count -> `custom`; `"learned": true`.
  Only the length is stored.
- A non-numeric account password cannot be typed on the pad (same as today). Settings refuses to set
  one. Recovery is SSH + `passwd` (documented in INSTALL-FP4). A keyboard fallback is P2 (task LS-4).

### 4.2 Verification (PAM, service `tessera`)

- Unchanged principle: `pam_start("tessera", <user>)`, `pam_authenticate(PAM_DISALLOW_NULL_AUTHTOK)`,
  `pam_acct_mgmt`, on a worker thread, conversation answers echo-off/echo-on prompts with the code.
- **No PAM fail delay.** pam_unix waits about 2 s after a failure by default. Tessera has its own
  escalating delays, and a 2 s stall after a wrong code feels broken. So: (1) packaging adds `nodelay`
  to the `auth` line of `/etc/pam.d/tessera`; (2) `PasscodeAuth` also sets `PAM_FAIL_DELAY` to a no-op
  callback (`pam_set_item(h, PAM_FAIL_DELAY, ...)`), in case the file is old.
- Target: wrong-code feedback (shake) within 250 ms of the last digit (est.; unix_chkpwd + sha512
  crypt is well under that on the A77 cores).
- Precedence: legacy record mode (4.8) > PAM > unavailable. Mock: `123456`.
- `/etc/pam.d/tessera` (new content):

```
# Tessera lock screen: the typed digits are the account password of the user running the shell.
# nodelay: Tessera applies its own escalating delays (docs/specs/biometrics.md 4.6).
auth     required pam_unix.so nodelay
account  required pam_unix.so
```

### 4.3 Pad layout (FP4)

Layout, colours, blur and key faces follow lockscreen spec 4.3. Changes and clarifications:

| Element | Spec |
|---|---|
| Title | "Enter Passcode" (20 pt Regular white), top 118. Lockout: "Phone Unavailable" |
| Dots | 13 pt, 24 pt centre to centre, top 154. Empty: 1.5 pt ring `Theme.onWallpaper`; filled: disc |
| Message line | top 178, 13 pt `Theme.onWallpaperSecondary`; content by precedence: lockout > failures > face reason > "Passcode Options" link > empty |
| Keypad | 3 x 4, 78 pt circles, column gap 24, row gap 16, top 250 (lockscreen spec values; the current 76/20/14 values move to these) |
| Grid cell left of 0 | **face key** (7.6) when `FaceAuth.allowed`, else empty |
| Grid cell right of 0 | **OK** in custom mode only: text "OK" 20 pt Regular white, no circle, centred in the 78 pt cell; 30 % opacity while nothing typed. **Empty in digits mode** |
| Bottom row, y centre 790 | left "Emergency" (only when telephony provides an emergency dialer, else hidden); right "Cancel" (nothing typed) / "Delete" (one or more digits), 17 pt Regular white, 44 pt hit areas |

The OK key moves from the footer into the grid so it never collides with "Emergency".

### 4.4 Entry behaviour

| Event | Behaviour |
|---|---|
| Key down | digit appended on **touch-down**; dot fills instantly (no animation); key face flashes (lockscreen 4.4); `Haptics.selection()` only if keyboard clicks are on |
| Last digit (digits mode) | dot fills, then `verify` on the next event-loop turn (`Qt.callLater`) so the filled dot is painted first. Keys stop accepting input; typed input during verification is dropped, not queued |
| OK (custom) | submits when at least 1 digit (PAM decides; Settings enforces 4..32) |
| Busy | if verification takes longer than 150 ms (est.), keypad fades to 0.4 (`Motion.fast`); never for quick answers, to avoid flicker |
| Delete | removes the last digit; that dot empties instantly |
| Cancel | closes the pad (spring, lockscreen 4.4), clears digits and any pending launch |
| Wrong code | `Haptics.notification(Error)`; dots shake: offset snaps to +22 pt and springs to 0 with start velocity -2600 pt/s, spring (0.22, 0.32); **all dots empty together 380 ms after the shake starts** (no per-dot animation); message updates (4.7); keys accept input again as soon as the dots are empty |
| Correct code | `Haptics.notification(Success)` (Tessera choice, quiet); dots stay filled; the layer flies away (lockscreen 4.2) with the pad on it; `FaceAuth.notePasscodeUnlock()`; `learnFormat` if `formatKnown` is false |
| Screen off | pad closes, digits forgotten; failures and delays persist |
| Reduce Motion | shake becomes two 6 pt nudges (lockscreen 2.3); everything else unchanged |

### 4.5 Changing the code (Settings -> Auth1 -> helper)

The code is the account password. Changing it in Settings **changes the account password** (also used
for SSH and the text console) and stores the chosen format.

Why a helper: pam_unix can only write `/etc/shadow` as root; neither the shell nor Settings is root.
The PAM `passwd` stack of the distribution would refuse 4-digit codes (pam_unix's default minimum
length is 6) and is not ours to edit. So Tessera ships a minimal setuid helper with its own PAM
service.

**`/usr/libexec/tessera/tessera-chauthtok`** (C, setuid root, built by modules/services, packaged with
`options="suid"`):

1. Refuse if the real uid is 0, if argv has anything beyond argv[0], or if stdin is a terminal (exit 5).
   Clear the environment, ignore SIGINT/SIGQUIT/SIGTSTP, set umask 077, close fds above 2.
2. User = `getpwuid(getuid())`: it can only change the caller's own password.
3. Read `old\0new\0` from stdin, at most 2 x 64 bytes; `mlock` the buffer. The new code must match
   `^[0-9]{4,32}$` (exit 3 otherwise).
4. `pam_start("tessera-passwd", user)`. Conversation: during `pam_authenticate` every echo-off/on
   prompt gets `old`. During `pam_chauthtok` the **first** echo-off prompt gets `old` and every later
   one gets `new`. This is keyed on order and style, never on prompt text, so it works in any locale.
   Info/error messages go to stderr (logged by the caller, never shown verbatim).
5. `pam_authenticate` (fail -> exit 2), `pam_acct_mgmt`, then `pam_chauthtok(h, 0)` (fail -> exit 3 if
   `PAM_AUTHTOK_ERR`/`PAM_AUTHTOK_RECOVERY_ERR`, else exit 4). `explicit_bzero` the buffers, `pam_end`,
   exit 0.
6. On any authentication failure, sleep 2 s before exiting (pam_unix's delay stays on in this stack too).
   Calling the helper directly is no better an oracle than `unix_chkpwd` or `su`, which any user process
   can already run.

`/etc/pam.d/tessera-passwd`:

```
# Tessera: change the account password from Settings (tessera-chauthtok).
auth     required pam_unix.so
account  required pam_unix.so
password required pam_unix.so sha512 shadow minlen=4
```

(musl's `crypt` has no yescrypt; sha512 matches the distribution's hashes.)

`PasscodeAuth.changeCode(old, new, kind)`:

1. Refuse while delayed (`delayed`). Validate `new`: `digits` needs exactly 4 or 6 digits; `custom`
   needs 4..32 digits (`invalidNew`).
2. Mock backend: compare `old` with the mock code; on success set it; done.
3. Run the helper with `QProcess` (stdin pipe, 20 s timeout, no shell); wipe the QByteArrays afterwards.
4. Exit 0: store `passcodeFormat` (`digits` + length, or `custom`), reset failures, emit. Exit 2:
   `wrongOld` and **count a failed attempt** (same counter and delays as the lock screen). Exit 3:
   `rejected`. Missing helper: `helperMissing`. Anything else: `system`.
5. If a legacy record exists (4.8), delete it after success.

### 4.6 Attempt delays (shared by the lock screen, Settings verify and change)

The reference platform's published escalation, adopted for every passcode check:

| Consecutive failures | Delay before the next attempt |
|---|---|
| 1-4 | none |
| 5 | 1 min |
| 6 | 5 min |
| 7 | 15 min |
| 8 | 15 min |
| 9 and more | 1 h (each further failure restarts 1 h) |

- `lockoutSecondsFor(n)`: n < 5 -> 0; 5 -> 60; 6 -> 300; 7, 8 -> 900; >= 9 -> 3600. This **replaces**
  the current 30 s / 1 / 5 / 15 / 60 min table (`modules/lockscreen/src/lockauth.cpp`), Settings'
  separate 30 s / 60 s / 5 min back-off (`apps/settings/src/passcodestore.cpp`) and core Passcode's back-off.
- Persisted in `auth-state.json` as today's LockAuth does: failure count + end time on CLOCK_BOOTTIME +
  boot id. Same boot: the remaining time, clamped to the step. New boot: the full step again (wall clock
  never trusted). A correct code clears everything. Locking the screen never clears a delay.
- No erase after 10 failures (out of scope; there is no secure wipe).
- Brute-force bound: with these delays a 6-digit code needs about 57 years on average by hand
  (24 tries a day after the ninth failure); a 4-digit code about 7 months. Settings states the 4-digit
  risk in the options sheet footer.

### 4.7 What the pad shows

| State | Title | Message line | Keys | Other |
|---|---|---|---|---|
| Normal, no failures | Enter Passcode | (empty) | enabled | face key if allowed |
| Scanning on the pad | Enter Passcode | (empty) | enabled | face key pulses (7.6) |
| After 1..4 failures | Enter Passcode | "1 Failed Passcode Attempt" / "N Failed Passcode Attempts" | enabled | |
| Assumed format, >= 2 failures | Enter Passcode | **"Passcode Options"** (tappable) replaces the failure count | enabled | 4.1 |
| Delayed | **Phone Unavailable** | "Try again in 1 minute" / "Try again in N minutes" / "Try again in 1 hour" (rounded up, refreshed each minute; switches to minutes below 1 h) | 40 % opacity, ignore touches | Emergency still works; face key hidden |
| Delay ended | Enter Passcode | "N Failed Passcode Attempts" | enabled | `Haptics` none |
| Verifying (> 150 ms) | Enter Passcode | unchanged | 40 % | |
| Face says passcode required | Enter Passcode | reason (5.3) | enabled | face key hidden |
| Face unavailable now (camera busy, dark) | Enter Passcode | "Face unlock unavailable" for 3 s, then empty | enabled | face key shown dimmed (40 %), tapping retries |
| Backend unavailable (no PAM) | (no pad; unlock is a plain swipe) | | | Settings shows the warning row |

Strings are Tessera's own. Plurals use `qsTr("%n Failed Passcode Attempt(s)", "", n)`.

### 4.8 Legacy pbkdf2 record (migration)

Today a code set in Settings or setup is stored as a pbkdf2 hash under `passcode` in settings.json and
**overrides PAM** (`LockAuth::recordSet`). That record is not the account password, which is what the
user asked to keep. Migration:

1. While a record exists (`legacyRecord` true), the lock screen keeps verifying against it (core
   `Passcode.verifyAsync`) in `digits` mode with the record's length. Nothing breaks on upgrade.
2. Settings shows a top row "Update Passcode" with the footer "Your passcode is now also the
   password of this phone's account. Enter the account password once to finish." It runs the change
   flow: "Enter Account Password" (custom pad: the old account password, `147147` unless changed over
   SSH), then "Enter New Passcode" (any code, it may be the same as the record's) and "Verify".
3. On success `PasscodeAuth` deletes the `passcode` record (core `Passcode.clear()`) and from then on
   only PAM is used.
4. Setup (modules/setup) stops writing the record (task SU-1). Settings' `PasscodeStore` stops writing
   it (task ST-1).

---

## 5. When the passcode is required (face policy)

### 5.1 Rules

Face unlock is not offered, and the pad says why, when any of these holds:

| # | Rule (reason code) | Source |
|---|---|---|
| 1 | The phone has not been unlocked with the passcode since it booted (`boot`). A shell restart within the same boot does not count as a boot | reference behaviour (after turn-on / restart) |
| 2 | The phone has not been unlocked by any method for more than **48 hours** (`idle`) | reference published rule |
| 3 | The passcode has not been used to unlock in the last **156 hours (6.5 days)** **and** face unlock has not been used to unlock in the last **4 hours** (`passcodeAge`) | reference published rule |
| 4 | **5** consecutive failed face attempts since the last unlock (`faceFailures`) | reference published rule |
| 5 | The power menu was opened while locked or unlocked (`lockdown`): opening it is the quick "passcode next time" gesture | reference has a hold-two-buttons equivalent |
| 6 | Face unlock was just turned on, re-enrolled or reset, the passcode changed, or face settings changed (`settings`), until the next passcode unlock | Tessera choice |
| 7 | Templates were made with another model (`model`; also sets `faceNeedsReenrol`) | Tessera |
| 8 | A passcode delay is running (`lockout`) | reference behaviour |

Interpretation note: the request also mentioned "48 h without passcode". Tessera uses the reference
rule (48 h without **any** unlock, rule 2) plus rule 3, which forces the passcode at least every 6.5 days
of regular face use. A stricter "48 h without the passcode" is one constant (`kPasscodeMaxAgeH`);
change it in one place if the owner prefers.

Turning face unlock **off** in Settings takes effect at once and needs nothing.

### 5.2 State and clocks

`auth-state.json` (services, 0600):

```json
{ "bootId": "…", "lastPasscodeUnlockMs": 123, "lastAnyUnlockMs": 456, "lastFaceUnlockMs": 789,
  "faceFailures": 0, "forced": "lockdown", "failed": 0, "lockoutEndMs": 0 }
```

All `*Ms` values are CLOCK_BOOTTIME milliseconds (it keeps counting through suspend and ignores wall-clock
changes) and are only valid for `bootId`. A different boot id means rule 1 applies and the clocks are
reset. Times are written on every unlock. The phone clock was a week off on the device
(`SUMMARY.md`, calendar section), so wall-clock time is never used.

`faceFailures` resets on any unlock. `forced` (rules 5-7) clears on a passcode unlock.

### 5.3 Reason text (pad message line, Settings)

| Reason | Pad message |
|---|---|
| `boot` | "Your passcode is required after a restart" |
| `idle` | "Your passcode is required after 48 hours" |
| `passcodeAge` | "Your passcode is required to keep face unlock on" |
| `faceFailures` | "Face not recognized. Enter your passcode." |
| `lockdown` | "Your passcode is required" |
| `settings` | "Your passcode is required to use face unlock" |
| `model` | "Set up face unlock again in Settings" |
| `lockout` | (the delay text wins, 4.7) |

On the resting lock screen there is no text for these; the padlock simply stays closed and no scan runs
(rules mean the camera is never started).

### 5.4 What counts as a face attempt

- One attempt = one scan that ended `failed`: a face was detected for at least 500 ms (est.) and never
  matched before the scan timeout.
- `noFace`, `tooDark`, `cameraBusy`, `cameraError`, `cancelled` do **not** count.
- One automatic scan per wake. Further scans need user intent: tap the padlock, swipe up (pad opens and
  rescans once), or the pad's face key. So 5 attempts cannot be burned by a phone lying face up.

---

## 6. Face engine (`tessera-faced`)

### 6.1 Camera

- libcamera C++ API (`libcamera::CameraManager`); QtMultimedia is not usable (2.1).
- Pick the camera with `properties::Location == CameraLocationFront`; if no camera reports a location,
  pick by model `imx576`; override with `[camera] id=` in `~/.config/tessera/faced.conf`.
- Configure one `StreamRole::Viewfinder` stream, the smallest size at least 640 x 480 the pipeline
  offers (softisp may only offer the sensor mode size; then downscale in the engine), pixel format
  RGB888/BGR888 or XRGB8888 (whatever softisp offers; convert with `cv::cvtColor`). 4 buffers.
- Orientation: rotate frames by `properties::Rotation` (fall back to `[camera] rotation=` and, failing
  that, 270, est.; verify on device, 12) so faces are upright for YuNet. Do not mirror for matching;
  mirror only the enrolment preview.
- Controls: auto exposure / gain on (`AeEnable` where supported); frame duration limit 33 ms.
- `acquire()` failure or `-EBUSY` at start -> `cameraBusy`; any other error -> `cameraError`. Never
  retry in a loop: one try per scan.
- Stop: `stop()` + `release()` within 100 ms of `CancelScan`, result, timeout or `maxCameraMs`. A
  watchdog in the daemon stops the camera at `maxCameraMs + 500 ms` no matter what.

### 6.2 Pipeline per frame

1. Drop frames until mean luma is within 40..220 (exposure settled) or 300 ms have passed.
2. Mean luma < 35 for 1.0 s -> `tooDark` (est.; no IR light, nothing to gain from waiting).
3. Downscale to 320 px wide (`INTER_AREA`), run YuNet (`FaceDetectorYN`, score threshold 0.80 (est.),
   NMS 0.3, top-k 5). Choose the largest face. Map landmarks back to the full frame.
4. Quality gate: face width >= 18 % of frame width (about 25-60 cm away, est.), roll (eye line angle)
   <= 20 degrees, both eye landmarks inside the frame. Failing frames only update guidance (enrolment).
5. `alignCrop` on the full-resolution frame -> 112 x 112; `feature()` -> 128 floats; L2-normalise.
6. Score = max cosine (dot product) over all templates.
7. Processing is capped at 10 fps for SFace; YuNet runs on every frame when blink detection is on (6.6).
   Always work on the newest frame and drop older ones.
8. Run inference on a worker thread pinned to the big cores (CPUs 6-7 on the FP4; use
   `sched_setaffinity`, fall back silently), OpenCV threads = 2.

### 6.3 Scan state machine

```
starting -> searching --face seen--> faceFound --2 of 3 frames >= T--> (requireBlink? awaitingBlink) -> matched
    |            |                        |                                        |
    |            +--noFaceLimit (2.5 s)---> noFace                                +--blink window over--> failed
    |                                     +--timeout (4.0 s from first face)--> failed
    +--busy/error--> cameraBusy / cameraError         any state --CancelScan--> cancelled
```

`timeoutMs` runs from the first detected face; `noFaceLimitMs` from the first settled frame;
`maxCameraMs` (6 s) caps the whole camera session.

### 6.4 Templates and matching rule

- Match when the score is **>= T** in **2 of the last 3 processed frames** of the same face track (box
  IoU > 0.3 between frames).
- **T = 0.50 (est.)** by default, read from `faced.conf [match] threshold=` (allowed 0.40..0.70). The
  model zoo's 0.363 is a balanced point, too lax for unlocking. Calibrate on the device (12): record the
  owner's scores over 30 unlocks in normal light and scores against 20 other faces (people present,
  never stored images), then set T halfway between the impostor maximum and the owner's 10th percentile.
  Never go below 0.45.
- Second-scan consistency at enrolment: every scan-2 template must score >= 0.55 (est.) against the
  scan-1 centre templates, else "This doesn't look like the first scan" and scan 2 restarts.

### 6.5 Scores are not shown

The UI never shows a score. Logs print scores only with `TESSERA_FACE_DEBUG=1`, never embeddings.

### 6.6 Optional liveness: blink

Off by default; the Settings toggle "Require Blink" turns it on.

- After `alignCrop`, the eyes sit at fixed points of the 112 x 112 crop (about (38, 52) and (74, 52)).
  Take a 24 x 14 px grey patch around each eye, normalise it to zero mean and unit variance.
- The **open reference** is the per-pixel median of the first 3 patches after the face first matched.
- Per frame (YuNet every camera frame, about 30 fps; SFace still at 10 fps): `o = NCC(patch, open
  reference)` per eye.
- **Blink** = both eyes' `o` drop below **0.55** for 1..12 consecutive frames (33..400 ms) and then
  return above **0.75** within 600 ms (all est.). A single-eye drop (wink, reflection) does not count.
- With blink required: after the face match the state is `awaitingBlink`. A blink within **3.0 s**
  (est.) -> `matched`, otherwise `failed` (counts as an attempt). The lock screen hints "Blink to
  unlock" after 1.0 s in `awaitingBlink` (7.3).
- Side effect: a sleeping owner (eyes closed) never matches with blink on.
- What it does not stop: a video of the owner blinking, a mask with eye holes. Settings says so.

### 6.7 Template file

`$XDG_DATA_HOME/tessera/face/templates.json`, written atomically (`QSaveFile`), mode 0600, directory
0700:

```json
{ "version": 1, "model": "sface-2021dec", "modelSha256": "0ba9fbfa…", "detector": "yunet-2023mar",
  "created": "2026-12-01T10:00:00Z",
  "templates": [ { "scan": 1, "pose": "centre", "vec": "<base64 of 128 little-endian float32>" } ],
  "adaptive": [] }
```

- Maximum 22 templates (2 scans x (3 centre + 8 directions)) plus up to 6 `adaptive` (P2, 6.9).
- If `modelSha256` differs from the installed model, the templates are unusable: `needsReenrol`,
  policy reason `model`, Settings shows "Set Up Face Unlock Again".
- No images, crops or landmarks are ever written. Delete = overwrite vectors in memory, unlink the file.

### 6.8 Enrolment algorithm

Head-pose estimate from YuNet's 5 landmarks (eye midpoint E, nose N, mouth midpoint M, inter-ocular
distance d):

- `yaw = (N.x - E.x) / d` (about 0 when frontal, about +-0.25 at 25 degrees, est.)
- `pitch = (N.y - E.y) / (M.y - E.y) - p0`, where p0 is the median of the first 10 frontal frames of the
  scan; scale pitch by 1.5 so both axes have a similar range.
- Direction `theta = atan2(-pitch, yaw)` in screen space (mirrored like the preview: turning the head
  to the user's left lights marks on the left of the screen); magnitude `r = hypot(yaw, 1.5 * pitch)`.

Progress ring: **72 marks**, one per 5 degrees. A mark lights when a frame passes the quality gate with
`r >= 0.10` and `theta` inside its 5-degree sector; the two neighbours on each side light too
(smoothing). A scan is complete when **>= 65 of 72 marks** are lit **and** the centre plus all 8
octants have a template. After 20 s, >= 54 marks with all octants is enough (est.; avoids stalls).

Templates per scan: centre = best 3 frames with `r < 0.05` by YuNet score x sharpness (variance of the
Laplacian on the aligned crop); each of 8 octants = best frame with `0.10 <= r <= 0.30`.

Guidance (`s guidance` in EnrolProgress), first matching wins:

| Condition | Guidance code | Text (Settings) |
|---|---|---|
| no face 1.5 s | `noFace` | "Position your face within the frame." |
| face width < 18 % | `closer` | "Move closer." |
| face width > 55 % | `farther` | "Move a little farther away." |
| mean luma < 35 | `dark` | "More light is needed." |
| roll > 20 degrees | `level` | "Hold your head straight." |
| more than one face | `oneFace` | "Make sure only you are in the frame." |
| no new mark for 4 s | `stall:<octant>` | "Move your head slowly to complete the circle." + an arrow toward the emptiest octant (7.8.3) |
| otherwise | `ok` | "Move your head slowly to complete the circle." |

Enrolment stops itself: 90 s total (`EnrolFinished(false, "timeout")`), the preview receiver leaving
the bus, `EnrolCancel`, or the Settings window losing focus (Settings calls `EnrolCancel`).

### 6.9 Adaptive update (P2)

Like the reference's use of implicit feedback: when a face scan fails with `0.35 <= best < T` and the
correct passcode is entered within 10 s, the best embedding of that scan is added to `adaptive` (FIFO,
max 6). Adaptive templates count for matching only if they also score >= 0.40 against an enrolled centre
template (est.), which stops slow drift toward another person.

---

## 7. Lock screen with face unlock

### 7.1 States (extends lockscreen spec 3.8)

| Face state | Lock glyph (y 50..72) | Bottom hint | Swipe up from unlock zone | Notification previews |
|---|---|---|---|---|
| off / not allowed | no glyph when face is off (unchanged); closed padlock when face is on but the passcode is required | (normal) | pad (passcode set) | hidden per setting |
| idle (allowed, no scan yet) | closed padlock | normal | pad; starts a scan (reason `pad`) | hidden |
| scanning | closed padlock + scan arc after 500 ms (7.2) | normal | pad, scan continues | hidden |
| awaiting blink | closed padlock + arc | "Blink to unlock" after 1.0 s | pad, blink still accepted | hidden |
| **matched** | **open padlock** (7.2) | **"Swipe up to open"** (stays while matched) + one home-indicator hint bounce | **layer follows the finger 1:1 and unlocks with no pad** (lockscreen 4.1 "no passcode" path) | **revealed** (7.4) |
| failed | closed padlock shakes (7.2) | normal | pad (one rescan) | hidden |
| no face / too dark / busy / error | closed padlock, no animation | normal | pad | hidden |

- **Open on Match** (setting, off by default, P2): a match while the lock screen rests unlocks at once
  (unlock flight from rest, `Motion.snappy`), like a phone without passcode. Off by default, because a
  glance at a notification should not unlock the phone.
- Matched ends when the screen turns off; auto-lock timing of the locked screen is unchanged.
- **Match while the pad is open** (the user swiped up early or is typing) or while the cover is still
  flying up: the open padlock is not shown, the pad and wallpaper fade and the home screen zooms in at
  once (`lock-swipe-to-passcode.md` 2.6). The digits typed so far are discarded. No haptic.
- **Match while the finger is still pushing the cover:** nothing jumps; the path chosen at touch-down
  holds. A commit goes straight home (the keys never take input), a cancel rests with the open padlock.
  The swipe's face attempt (reason `pad`) starts as the drag starts, not after the release.
- **Match while the pad is going back** (Cancel, swipe down, idle timeout): no automatic unlock; the
  resting screen shows the open padlock.
- A pending launch (lockscreen 4.6) runs after a face unlock exactly as after a passcode unlock.
- Tap on the padlock (44 x 44 pt hit area) when idle/failed/no face: `FaceAuth.scan("tap")`.

### 7.2 Glyph and motion

Padlock (original drawing, QML `Shape` or an SVG drawn in `modules/lockscreen/assets/`; "original work"
in the commit body): body 16 x 12 pt rounded rect radius 3 (filled `Theme.onWallpaper`); shackle an
inverted U, 10 pt wide outer, 8 pt tall, 2.2 pt stroke, legs entering the body top; centred x, glyph
box 22 x 22 pt at y 50.

| Motion | Spec |
|---|---|
| Scan arc | 1.5 pt stroke circle arc, radius 17 pt around the glyph centre, 90-degree sweep, `Theme.onWallpaper` at 70 %, rotates 300 deg/s (a continuous rotation, not a spring: it does not move position). Fades in (`Motion.fast`) only if the scan has run 500 ms without a result; fades out on any result |
| Open on match | shackle rises 3 pt and swings -28 degrees about the foot of its right leg, spring (0.40, 0.62) (small overshoot); the whole glyph bumps scale 1.0 -> 1.12 -> 1.0 with `Motion.bouncy`; scan arc fades out at the same time |
| Close (screen off / re-lock) | no animation (snaps closed while dark) |
| Failure shake | glyph x offset snaps to +8 pt and springs to 0 with start velocity -900 pt/s, spring (0.22, 0.32) |
| "Swipe up to open" | 15 pt Regular, white 72 %, 16 pt above the home indicator; fades in `Motion.normal`; the home indicator lifts 12 pt and springs back (0.40, 0.55) once |
| Reduce Motion | arc becomes a 0.6 <-> 1.0 opacity pulse of the glyph (1.2 s period); open = crossfade closed -> open glyph over `Motion.fast`, no scale bump; shake = two 4 pt nudges |

### 7.3 Messages on the resting lock screen

Only two texts ever appear there: "Swipe up to open" (matched) and "Blink to unlock" (awaiting blink),
both in the hint slot above the home indicator. Failure, darkness and camera trouble are silent on the
resting screen; reasons appear on the pad only (5.3, 4.7).

### 7.4 Previews revealed after a match

With "Show Previews: When Unlocked", notification rows show a generic body while locked. On a match,
the rows cross-fade to the full content (`Motion.normal`) and their heights spring to the new size
(`Motion.standard`); collapsing back happens silently when the screen turns off. The notifications
module reads `ShellState.lockAuthenticated` (core request, task CO-1). Until core adds it, read
`FaceAuth.matched` directly (notifications already depends on services).

### 7.5 Haptics

| Event | Haptic |
|---|---|
| Automatic scan fails (wake) | none (the phone may be on a table or in a hand not looking) |
| Scan the user started fails (tap on padlock, pad face key) | `notification(Error)` |
| Match (any) | none |
| Face unlock completes the unlock | none |
| Wrong passcode | `notification(Error)` |
| Correct passcode | `notification(Success)` (existing Tessera choice) |
| Passcode key | `selection()` only when keyboard clicks are on |

### 7.6 Face key on the pad

Grid cell left of "0" (78 x 78 pt, no circle): a face glyph (original drawing: rounded-square corner
brackets 30 pt, two short eye strokes, a nose hook, a smile arc, 2 pt strokes, `Theme.onWallpaper`).
Visible when `FaceAuth.allowed`; tap -> `FaceAuth.scan("pad")`. While scanning it pulses opacity
1.0 <-> 0.45 (0.8 s period; Reduce Motion: static 0.6). objectName `passcodeFaceKey`. Accessible name
"Try face unlock again".

### 7.7 Accessibility

- Padlock: `Accessible.name` "Locked" / "Unlocked"; when matched, the lock screen announces "Unlocked.
  Swipe up to open." once.
- Pad: dots row `Accessible.name` "N of 6 digits entered" (or "N digits entered" in custom mode).
- "Passcode Options" is a button with that name. The face key is described in 7.6.

### 7.8 objectNames (tests and tessera-shot)

`lockGlyph`, `lockGlyphShackle`, `lockScanArc`, `lockOpenHint`, `passcodeFaceKey`, `passcodeOk` (now
in the grid), `passcodeOptions`, `passcodeOptionsSheet`, existing `passcodePad`, `passcodeTitle`,
`passcodeDots`, `passcodeMessage`, `passcodeCancel`, `key0`..`key9`, `padDismissDrag`.

---

## 8. Settings: Face Unlock & Passcode

### 8.1 Root row

"Face Unlock & Passcode" when `faceAvailable`, otherwise "Passcode". Value: "On"/"Off" (passcode).
Deep links: `tessera-settings://passcode` (existing) and `tessera-settings://faceunlock` (same page).

Opening the page when a passcode is set first asks for it (full-screen pad sheet in the current format,
title "Enter Passcode", auto-submit, same delays). Success keeps a token for the page (3.3). Cancel pops
the page.

### 8.2 Page structure

```
[Update Passcode]                          (only if legacyRecord; 4.8)

USE FACE UNLOCK FOR                        (only if faceAvailable)
  Phone Unlock                      [toggle]   disabled until enrolled
  footer: "Face unlock uses the regular front camera. A photo or video of you, or someone who looks
           like you, may unlock your phone. Your passcode is always safer."
  Set Up Face Unlock            >          (not enrolled)
  Reset Face Unlock                        (enrolled; destructive; alert "Reset face unlock?" Cancel/Reset)

LIVENESS                                   (enrolled)
  Require Blink                     [toggle]
  footer: "Face unlock waits for you to blink. This stops a still photo, not a video."
  Open on Match                     [toggle]   (P2)
  footer: "Unlock as soon as your face is recognized, without swiping up."

  Turn Passcode Off / Turn Passcode On     (Off: destructive alert "Turn off passcode? Face unlock will be
                                            turned off too and anyone can use this phone.")
  Change Passcode               >
  Passcode Format                 6-Digit Numeric      (value only)
  footer: "Your passcode is also the password of the account 'user' (used for SSH and the text console)."

  footer: "After 5 wrong attempts the phone waits 1 minute, then 5 minutes, then 15 minutes, then up to an hour."
```

Rows use Tessera.Kit `InsetGroupedList`, `ListSection`, `ListRow`, `Hint`, `Alert` like today's page.
Face rows are absent (not disabled) when `faceAvailable` is false; one footer then says "Face unlock
needs the tessera-face package and a working front camera."

### 8.3 Enrolment flow (full-screen sheet, always dark)

Layout (FP4): black background; "Cancel" top-left (17 pt, accent, y 60); preview circle 236 pt diameter
centred at y 300 (mirrored, clipped round, cover-scaled); ring of 72 marks: each 3 x 18 pt rounded,
inner end at radius 128 pt, unlit white 30 %, lit `Theme.green`, lighting springs length 18 -> 24 -> 18
pt (`Motion.bouncy`) with a 6 ms stagger per neighbour; title 22 pt SemiBold at y 520; body 17 pt
Regular `Theme.secondaryLabel` (Kit equivalent) below; primary button 50 pt tall, radius 14, accent
fill, 24 pt side insets, 34 pt above the bottom safe area.

| Step | Circle | Title / body | Button | Notes |
|---|---|---|---|---|
| Intro | face outline glyph (7.6) at 96 pt, ring unlit | "Set Up Face Unlock" / "Look at your phone to unlock it." + a warning card (Material, radius 14): "**Less secure than your passcode.** This phone has no depth sensor. A photo or video of you, or a person who looks like you, may unlock it. Use your passcode if that matters to you." | "Get Started" (enabled once the card has scrolled into view); secondary "Not Now" | |
| Passcode | sheet pad | "Enter Passcode" | | skipped if the page token is fresh |
| Position | live preview, ring unlit | "Position your face within the frame." | | camera starts here; guidance from 6.8 |
| Scan 1 | preview; marks light with progress; stall arrow: a 24 pt chevron outside the ring pointing to the emptiest octant, pulsing | "Move your head slowly to complete the circle." | | |
| Scan 1 done | ring all green, preview frozen (blurred 20 pt) | "First scan complete." / "Now move your head slowly once more." | "Continue" | `notification(Success)` |
| Scan 2 | ring reset to unlit, same as scan 1 | "Move your head slowly to complete the circle." | | consistency check 6.4 |
| Done | green ring, check glyph (original) | "Face Unlock Is Set Up" / "Look at your phone to unlock it. You will still need your passcode after a restart and from time to time." | "Done" | `notification(Success)`; Phone Unlock toggle turns on; policy `settings` until the next passcode unlock |
| Errors | preview stops | "Camera in use. Close the app that uses the camera and try again." / "Face unlock can't use the camera." / "Face not detected." / "This doesn't look like the first scan." / "Set up took too long." | "Try Again" | |

Cancel at any point: `EnrolCancel`, the sheet closes, no message (nothing is stored before Commit).

### 8.4 Change Passcode flow (sheet)

1. "Enter your old passcode" (pad in the current format; custom mode shows OK). Wrong -> shake + error
   haptic + "N Failed Passcode Attempts"; delays apply.
2. "Enter your new passcode" in the format chosen (default: the current one; 6 digits if unknown). A
   text button **"Passcode Options"** under the keypad opens the action sheet "4-Digit Numeric Code",
   "6-Digit Numeric Code", "Custom Numeric Code", "Cancel". Footer of the 4-digit choice: "A 4-digit code
   is much easier to guess."
3. Weak-code check (Tessera list: all digits equal, ascending or descending runs such as `123456` or
   `654321`, `147147`-style repeats of a 3-digit half, `0000`, `1234`): alert "This passcode can be easily
   guessed." with "Use Anyway" / "Change".
4. "Verify your new passcode." Mismatch -> shake, "Passcodes did not match. Try again.", back to step 2.
5. Spinner "Changing…" (`ChangePasscode`); success -> `notification(Success)`, the sheet closes, the
   format row updates. Errors: `rejected` -> "This passcode isn't allowed. Choose another."; `system` /
   `helperMissing` -> alert "Couldn't change the passcode." with "OK".

"Turn Passcode On" runs steps 1 (account password, custom pad, title "Enter Account Password") to 5.
After the change, Settings calls `VerifyPasscode` with the new code to get a token and then
`SetPasscodeEnabled(token, true)`. "Turn Passcode Off" only flips `passcodeEnabled` (the account
password is unchanged).

### 8.5 Settings implementation notes

- New `AuthClient` (C++, apps/settings) behind an interface with a mock (the app's existing pattern);
  the real one uses QtDBus to `org.tessera.Auth1`. Preview JPEGs go into a `QQuickImageProvider`
  (`image://face/preview`), memory only.
- `PasscodeStore` stops writing the `passcode` record; it keeps reading it to show "Update Passcode"
  until `legacyRecord` is false.

---

## 9. Privacy, power and failure handling

- **Never stored:** frames, crops, landmarks, scores. Preview frames exist only in memory, only during
  enrolment, only as unicast D-Bus signals to Settings (JPEG, 240 x 240, quality 70, about 10 fps), and
  Settings discards them on close.
- **No network:** the daemon links no network code and opens no sockets except the session bus. Models
  come from the package, never downloaded at runtime.
- **Camera never stays on:** opened only for a scan or enrolment; hard cap 6 s per scan; one automatic
  scan per wake; closed on screen off, unlock, call, power menu, or when the policy says passcode. A
  daemon watchdog closes it regardless. No camera during calls or while the proximity sensor reports
  near (when power exposes it, P2).
- **Camera indicator:** system face scans while locked do not show an app camera indicator. Settings
  explains in the face footer: "The front camera turns on for a few seconds when you wake the phone."
- **Camera busy:** if an app holds the camera (the Camera app currently keeps streaming in the
  background, `SUMMARY.md`), the scan ends `cameraBusy`, the pad shows "Face unlock unavailable" once,
  and nothing retries. Task CA-1 makes the Camera app release the sensor when it is not in front.
- **Daemon missing or crashed:** FaceAuth sees no owner of `org.tessera.FaceEngine1` (activation
  failure) -> `available` false; a crash during a scan -> `FaceError`, the pad works as usual.
- **Model files missing:** `noModels` -> `available` false; Settings shows the package footer.
- **Templates unreadable / wrong permissions** (not 0600 or not owned by the user): refuse to load
  (`needsReenrol`), log one warning.

---

## 10. Mock mode, tests and screenshots

### 10.1 Mock behaviour (`TESSERA_MOCK=1`)

- `PasscodeAuth`: backend `mock`, code `123456`, `digits` / 6 known format; `TESSERA_MOCK_PASSCODE=1`
  turns the passcode on (as today); `changeCode` works in memory.
- `FaceAuth`: backend `mock`, `available` true, `enrolled` false unless `TESSERA_MOCK_FACE=1` (then
  enrolled and enabled, policy satisfied). A scan resolves after `mockLatencyMs` with `mockResult`
  (default `match`). Policy rules run on the injected clock / boot id.
- `AuthService` registers on the session bus only outside tests; tests use it in-process or on a
  private bus (`QDBusConnection::connectToPeer` / `dbus-run-session` in the test command).
- Settings `AuthClient` mock: in-memory code `123456`, scripted enrolment (ticks fill over 2 s per scan,
  preview = a generated gradient image, no camera).
- The engine is never started in mock mode.

### 10.2 Tests (each module's `tests/`)

services (`scripts/test.sh -L services`):

- `tst_passcodeauth.cpp`: lockout table (0,0,0,0,60,300,900,900,3600,3600); persisted delay same boot /
  new boot; format learn (4 -> digits4, 6 -> digits6, 5 -> custom); change in mock (ok, wrongOld counts a
  failure, invalidNew); legacy record precedence; PAM conversation answers prompts in the
  authenticate/chauthtok order with a stub message list; fail-delay callback set.
- `tst_chauthtok` (C, built only on Linux with PAM): helper refuses argv, tty stdin, non-digit new code,
  oversize input (exit codes 5/5/3/5) without touching PAM (run as the normal user: it is not setuid in
  the build tree, so PAM calls are not reached for these cases).
- `tst_facecore.cpp` (no OpenCV): cosine/argmax over synthetic unit vectors; 2-of-3 rule and track IoU;
  thresholds clamp 0.40..0.70; pose -> 72-mark coverage from synthetic landmark streams (full circle
  completes, a missing octant stalls and reports `stall:<octant>`); blink detector on synthetic NCC
  series (blink, wink, slow close, no blink); template JSON round trip, 0600 check, model sha mismatch
  -> needsReenrol.
- `tst_faceauth.qml`: wake (`screenOn` true while locked) starts a scan; `match` -> `matched` true;
  5 x `nomatch` -> `passcodeRequired`, reason `faceFailures`; `noface` does not count; new boot id ->
  `boot`; 48 h injected idle -> `idle`; 156 h since passcode and 4 h since face -> `passcodeAge`, but
  not with a face unlock 3 h ago; `powerMenuOpen` -> `lockdown`; `notePasscodeUnlock` clears all;
  screen off cancels; unlock cancels.
- `tst_authservice.cpp`: token issue / expiry (injected clock) / bound to sender / revoked on lock;
  methods refused while locked; SetFaceOptions token rules (off without token ok, on without token
  refused).

lockscreen:

- `test_autoSubmitSixDigits` (no OK visible, `verified` after the 6th key with no other input),
  `test_autoSubmitFourDigits`, `test_customModeShowsOkInGrid` (OK inside the keypad grid, y < Cancel's),
  `test_okDisabledWhenEmpty`, `test_inputIgnoredWhileVerifying`, `test_wrongCodeClearsAll` (all dots
  empty at 380 ms, shake offset non-zero at 50 ms), `test_passcodeOptionsAfterTwoFailuresWhenAssumed`
  (and absent when format known), `test_optionsSwitchToCustom`, `test_lockoutTitleAndMinutes` (scaled
  delays), `test_faceMatchedOpensPadlock`, `test_swipeUnlocksWithoutPadWhenMatched`,
  `test_matchWhilePadOpenUnlocks`, `test_faceKeyOnlyWhenAllowed`, `test_requireReasonMessage`,
  `test_noScanArcBefore500ms`, `test_autoFailNoHaptic` / `test_tapRetryFailHaptic` (Haptics mock log).

settings:

- `tst_settings.qml` (mock AuthClient): page asks for the passcode first; change flow happy path,
  mismatch, wrong old, weak-code alert, options sheet -> 4 digits stored; face rows hidden when
  unavailable; enrolment mock to Done turns the toggle on; Reset; Require Blink toggle needs a token to
  turn off.

### 10.3 tessera-shot states

Lock screen (`modules/lockscreen/screens/`, scale 2, light and dark where it matters):

```sh
S='{"locked":true}'
F='{"FaceAuth":{"mockEnrolled":true,"enabled":true,"mockState":"%s"}}'
TESSERA_MOCK=1 TESSERA_MOCK_PASSCODE=1 build/bin/tessera-shot --state "$S" \
  --set "$(printf "$F" FaceScanning)" --out modules/lockscreen/screens/lock-face-scanning.png
#  FaceMatched -> lock-face-matched.png (open padlock, "Swipe up to open")
#  FaceFailed  -> lock-face-failed.png (mid-shake: add --script '[{"wait":60},{"shot":"..."}]')
#  pad with face key: --script '[{"drag":{"from":[196,830],"to":[196,500],"ms":250}},{"wait":600},{"shot":"modules/lockscreen/screens/lock-pad-face.png"}]'
#  passcode required: --set '{"FaceAuth":{"mockEnrolled":true,"enabled":true,"mockRequireReason":"boot"}}' + swipe up -> lock-pad-required.png
#  custom mode: --set '{"LockAuth":{"variableLength":true}}' -> lock-pad-custom.png
#  lockout: --set '{"LockAuth":{"lockoutScale":0.01}}' + 5 wrong codes -> lock-pad-lockout.png
```

Settings (`apps/settings/screens/`): `settings-faceunlock.png`, `settings-faceunlock-dark.png`,
`settings-face-intro.png`, `settings-face-scan1.png` (mock, half the ring lit), `settings-face-done.png`,
`settings-passcode-options.png`, `settings-passcode-update.png` (legacy banner).

---

## 11. Rejected or deferred

| Idea | Decision |
|---|---|
| Attention-aware dimming (keep the screen on while looked at, lower alert volume) | **Rejected**: needs the camera on whenever the screen is on. Battery, privacy and camera contention cost too much on this hardware |
| "Require attention" (eyes open, looking at the screen) | partly covered by Require Blink (eyes closed never matches); gaze is not estimated |
| Masks, glasses-specific modes, alternate appearance | P2 (alternate appearance = a second template set, same file) |
| Face for apps / payments / Settings changes | out of scope; face never answers PAM |
| Screen-as-flash in the dark | rejected: blinding at night, and a white screen gives a poor face image anyway |
| ONNX Runtime instead of OpenCV DNN | rejected for now: 35 MB more and a second inference stack; OpenCV also brings the detector and the aligner |
| QtMultimedia camera | not usable on the FP4 (2.1) |
| Erase data after 10 failed passcodes | out of scope |

---

## 12. Device verification checklist (owner, on the FP4)

Run after SV-3 lands (the first step can be done today):

1. `apk add libcamera-tools`; `cam -l` lists three cameras; note the id of `imx576` and whether a
   location is printed. `cam -c <id> --capture=30 --file=/tmp/f#.ppm` (developer check only, delete the
   files afterwards): frames arrive, the face is upright after the rotation the engine will apply.
2. `tessera-faced --self-test` prints: camera id, chosen size/format, rotation, time to first frame,
   model load time, YuNet and SFace ms per frame, then exits (no files written).
3. Enrol, then unlock 20 times in daylight and indoor light; `TESSERA_FACE_DEBUG=1` logs scores and
   wake-to-match times; check p50 <= 1.0 s, p90 <= 1.8 s.
4. Impostor check: 3 other people, 5 tries each, must all fail at the chosen T; a printed photo with
   Require Blink on must fail.
5. With the Camera app open in the background the lock screen shows "Face unlock unavailable" on the pad
   and nothing hangs.
6. Change the passcode in Settings to a 4-digit code; SSH login works with the new code; the lock screen
   submits on the 4th digit; change it back to 6 digits.

---

## 13. Implementation tasks

Each task touches one module, app or packaging directory. Effort: S < 1 day, M 1-3 days, L > 3 days.
Order within a priority is the suggested build order.

### P0

**PK-1 (packaging/pam.d, S): PAM services.** `tessera`: add `nodelay` to the auth line (4.2).
New `tessera-passwd` (4.5). Acceptance: files match the spec text; `scripts/test.sh` green
(`legal.names`); a comment in each file names its user.

**SV-1 (modules/services, L): PasscodeAuth, chauthtok helper, Auth1 passcode methods.** Move PAM
verification and the persisted delays from LockAuth into `PasscodeAuth` (3.6) with the new delay table
(4.6), `PAM_FAIL_DELAY` no-op, format store and learning (4.1), legacy record precedence (4.8),
`changeCode` via `tessera-chauthtok` (4.5; C source in `modules/services/helpers/`, installed to
`libexec/tessera`, setuid set by packaging), `AuthService` exporting the passcode part of
`org.tessera.Auth1` (3.3: GetState, VerifyPasscode, ChangePasscode, SetPasscodeEnabled, tokens).
Migration of `lockscreen.conf [lock] passcode` and `[state]` into settings.json / auth-state.json.
Acceptance: `tst_passcodeauth`, `tst_chauthtok`, `tst_authservice` (10.2) green; mock mode unchanged;
`scripts/build.sh` warning-free; README lists the new public types and files.

**LS-1 (modules/lockscreen, M): Pad: auto-submit, custom OK, options, delays.** `LockAuth` forwards to
`PasscodeAuth` (API and existing tests unchanged); PasscodePad per 4.3/4.4/4.7: no OK in digits mode,
OK in the grid cell for custom, "Passcode Options" escape hatch, metrics 78/24/16, busy dim after
150 ms, input dropped while verifying, lockout title and minute text, `learnFormat` after success.
Acceptance: the lockscreen tests listed in 10.2 for the pad; screenshots `lock-pad-custom.png`,
`lock-pad-lockout.png`, `lock-passcode.png` refreshed.

**ST-1 (apps/settings, M): Passcode page over Auth1.** `AuthClient` (+ mock); page entry asks for the
passcode; Change / Turn On / Turn Off flows (8.4) with options sheet, weak-code alert, verify step;
"Passcode Format" row; "Update Passcode" legacy row (4.8); `PasscodeStore` stops writing the record and
its separate back-off. Acceptance: settings tests in 10.2 (passcode part); screenshots
`settings-passcode-options.png`, `settings-passcode-update.png`.

**PK-2 (packaging/pmos, S): Ship the helper and PAM file.** `tessera` APKBUILD: `options="suid"`
(plus the existing `!pmb:crossdirect`), `chmod 4755` on `usr/libexec/tessera/tessera-chauthtok` in
`package()`, install `/etc/pam.d/tessera-passwd`; README section "Passcode = account password".
Acceptance: `abuild` packages without a suid warning; `apk info -L tessera` lists both PAM files and
the helper with mode 4755 (check `tar -tvzf` of the apk).

**SV-2 (modules/services, M): FaceAuth policy + mock + Auth1 face methods.** `FaceAuth` (3.5) with the
policy engine (section 5, auth-state.json, CLOCK_BOOTTIME + boot id, injectable clock), scan triggers
and cancels (3.5), mock backend (10.1), engine client (D-Bus to FaceEngine1, activation, `Prepare` on
lock, `Release` 30 s after unlock), Auth1 face methods and unicast enrolment proxying (3.3); the
OpenCV-free `facecore` library (matcher, 2-of-3, coverage ring, guidance, blink detector, template
file). Acceptance: `tst_facecore`, `tst_faceauth`, face part of `tst_authservice` green on the host
without OpenCV or libcamera.

**SV-3 (modules/services, L): tessera-faced engine.** Optional target (built only when
`find_package(OpenCV 4.8 COMPONENTS core imgproc dnn objdetect)` and `pkg_check_modules(libcamera)`
succeed): libcamera front camera (6.1), pipeline (6.2), state machine (6.3), matching (6.4), blink (6.6),
template file (6.7), enrolment (6.8), FaceEngine1 (3.4) with the caller check, watchdog, idle exit,
`--self-test` (12.2), `faced.conf`, D-Bus activation file; models looked up in
`${CMAKE_INSTALL_DATADIR}/tessera/face` or `TESSERA_FACE_MODELS`; `faced/fetch-models.sh` for developers
(pinned URLs + sha256, 2.2). Acceptance: builds warning-free where deps exist and is skipped cleanly
where they do not; `--self-test` with models and no camera exits 3 with "no front camera" and no files
written; all facecore tests reused; device checklist 12.1-12.5 handed to the owner in the PR body.

**LS-2 (modules/lockscreen, M): Face states on the lock screen.** Padlock glyph (original drawing),
scan arc, open/shake motion, "Swipe up to open", "Blink to unlock", swipe-up without pad when matched,
match while the pad is open, face key (7.6), reason messages (5.3), haptics (7.5), accessibility (7.7),
Reduce Motion variants, `FaceAuth.notePasscodeUnlock()` / `noteUnlock()` calls. Acceptance: face tests
in 10.2; screenshots `lock-face-scanning.png`, `lock-face-matched.png`, `lock-face-failed.png`,
`lock-pad-face.png`, `lock-pad-required.png` (light + dark for matched).

**ST-2 (apps/settings, M): Face unlock section and enrolment sheet.** Rows and footers (8.2),
enrolment flow (8.3) with live preview provider, 72-mark ring, stall arrow, errors, Reset, Require Blink;
cancels enrolment when the window deactivates. Acceptance: settings face tests in 10.2 with the mock;
screenshots `settings-faceunlock.png` (+ dark), `settings-face-intro.png`, `settings-face-scan1.png`,
`settings-face-done.png`.

### P1

**PK-3 (packaging/pmos, M): `tessera-face` subpackage.** Daemon + D-Bus service file + models +
licence files; `makedepends` `opencv-dev libcamera-dev`; `depends` `libcamera libcamera-ipa` (OpenCV
libs come in through `so:` deps); `source=` the two models and two LICENSE files from pinned Hugging Face
commits, `sha512sums` filled, sha256 cross-checked against 2.2 in `prepare()`; licence field
`GPL-3.0-or-later AND MIT AND Apache-2.0`; `postmarketos-ui-tessera` depends on `tessera-face`.
Acceptance: `apk info -L tessera-face` shows `/usr/libexec/tessera/tessera-faced`,
`/usr/share/tessera/face/face_detection_yunet_2023mar.onnx`, `.../face_recognition_sface_2021dec.onnx`,
`/usr/share/licenses/tessera-face/`; installed size about 40 MB plus deps.

**CO-1 (modules/core, S): `ShellState.lockAuthenticated`.** bool, W: lockscreen (true while locked and
matched; false on screen off / unlock). Acceptance: core test; lockscreen README `Writes:` updated by
the lockscreen owner afterwards.

**NT-1 (modules/notifications, S): Reveal previews after a match.** 7.4. Acceptance: test with
`ShellState.lockAuthenticated` toggled (or `FaceAuth.mockState` before CO-1): hidden body -> full body,
height grows; screenshot `nc-lock-revealed.png`.

**PW-1 (modules/power, S): Wake intent and lockdown.** Call `FaceAuth.scan("wake")` on power-key press
while blanked (before the display ramp), so the camera starts in parallel; opening the power menu calls
`FaceAuth.requirePasscode("lockdown")`. Acceptance: power test with the FaceAuth mock: scan requested
on key press, not on key release; lockdown reason after the power menu.

**CA-1 (apps/camera, S): Release the sensor when not in front.** Stop the camera when the window is
suspended/hidden or the phone locks (see `docs/core-requests/kit-camera.md` request 6). Acceptance:
app test with a fake suspend; on the device the face scan does not end `cameraBusy` after the Camera
app was used.

### P2

**LS-3 (modules/lockscreen, S): Open on Match.** 7.1 setting. Acceptance: test: matched while resting
with `openOnMatch` -> `locked` false without a drag.

**SV-4 (modules/services, M): Adaptive templates and alternate appearance.** 6.9; second template set.
Acceptance: facecore tests for the drift guard and the FIFO limit.

**SV-5 (modules/services, S): Proximity gate.** Skip the wake scan while the proximity sensor reports
near (needs power to expose a claim outside calls; core-request if it is not reachable from services).
Acceptance: FaceAuth test with an injected proximity value.

**SU-1 (modules/setup, M): Setup assistant passcode and face steps.** Use `PasscodeAuth.changeCode`
(old = install password, asked as "Enter the password you chose when installing"), stop writing the
pbkdf2 record, optional "Set Up Face Unlock Later" note. Acceptance: setup tests with the mock.

**LS-4 (modules/lockscreen, M): Alphanumeric fallback.** "Use Keyboard" in custom mode for account
passwords with letters (text field with the Tessera keyboard on the lock screen; core/keyboard request
if the input method is not available there). Acceptance: test entering a letter password in mock.
