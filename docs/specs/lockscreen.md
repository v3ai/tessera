# Lock Screen, notifications, Notification Center and live activities: functional spec

Clean-room specification for `modules/lockscreen`, `modules/notifications` and the pieces of
`modules/core`, `modules/services`, `modules/statusbar`, `modules/widgets` and `apps/settings` they
need. Written from study of the reference platform's public design guidance and session material,
in our own words; implementers must not consult the reference corpus. Numbers are facts or, where
marked **(est.)**, our engineering estimate. All sizes are logical points on the Fairphone 4
profile (393 x 851 pt, status bar 44 pt, home indicator zone 21 pt, waterdrop cutout x 172..221,
y 0..26) unless stated otherwise.

Contents

1. Overview and design intent
2. Shared tokens and conventions
3. Lock screen layout
4. Unlocking: gesture, animation, passcode
5. Notification platter (card) anatomy
6. Grouping and stacking
7. Gestures on notifications
8. Expanded notification ("long look")
9. Notification actions
10. Banners
11. Notification Center (cover sheet) and history
12. Delivery policy: urgency, Do Not Disturb, previews, summary
13. Live activities
14. Haptics
15. Accessibility
16. Appearance: dark mode, materials, reduced transparency
17. Edge cases
18. Current Tessera vs spec
19. Implementation tasks

---

## 1. Overview and design intent

The lock screen is the most-seen surface of the phone. It must feel calm, glanceable and physical:

- **Glanceable first.** Time, date, a few small accessories, then what changed since the user last
  looked (new notifications, live activities, now playing). Nothing else.
- **One continuous sheet.** The lock screen and the Notification Center are the same object (a
  "cover sheet"). Pulling the Notification Center down while unlocked brings the lock screen
  visuals down over the current app or home screen, minus the lock. Unlocking pushes the same
  sheet up and away.
- **Everything follows the finger.** Unlock, cover sheet, banners, notification rows, stacks:
  1:1 tracking while touched, release velocity handed to a spring, every animation interruptible
  mid-flight.
- **Respect attention.** Notifications arrive quietly by default, group by app, collapse into
  stacks, and move into history once seen. Only urgent things interrupt during Do Not Disturb.
- **Privacy on the lock screen.** Previews hidden while locked when the user asks; actions that
  touch user data require authentication first and resume automatically after it.

Out of scope here: the power menu, emergency calling, the control center, widgets on the home
screen, and the always-on display (a short note is in 16.4).

---

## 2. Shared tokens and conventions

### 2.1 Geometry (FP4, 393 x 851)

| Token | Value | Notes |
|---|---|---|
| `platterInset` | 11 pt | side gap of notification / live activity platters (platter width 371 pt on a 393 pt screen) |
| `platterWidth` | screen width - 2 x 11 = 371 pt | same width for notifications, stacks, live activities, now playing |
| `platterPadding` | 14 pt | inner margin on all four sides of notifications and live activities |
| `platterRadius` | 22 pt (`Theme.radius.banner`) | concentric with a 38 pt icon (radius 8.5) + 14 pt padding |
| `platterGap` | 8 pt (est.) | vertical gap between platters / groups in a list |
| `appIcon` | 38 pt, continuous-corner tile, radius = 0.225 x size | leading edge of a notification |
| `quickControl` | 50 pt circle | flashlight / camera on the lock screen |
| `homeIndicator` | 134 x 5 pt, radius 2.5, 8 pt above the bottom edge | already in Tessera |
| `unlockZone` | bottom 80 pt of the screen, full width | see 4.1 |

### 2.2 Type (Inter / Inter Display, through `Theme`)

| Use | Size / weight | Theme token (existing or new) |
|---|---|---|
| Lock clock | 108 pt (est.), Inter Display SemiBold, tracking -2, tabular figures | `Theme.lockClock` (today 96 pt) |
| Lock date / inline accessory | 20 pt SemiBold | `Theme.lockDate` |
| Notification title | 15 pt SemiBold | `weighted(Theme.subheadline, DemiBold)` |
| Notification body | 15 pt Regular, line height 20 pt | `Theme.subheadline` |
| Notification timestamp | 13 pt Regular, secondary | `Theme.footnote` |
| Group header app name | 20 pt SemiBold | `Theme.title3` |
| Section header ("Notification Center") | 20 pt SemiBold | `Theme.title3` |
| Pill / button label | 13 pt SemiBold | `weighted(Theme.footnote, DemiBold)` |
| Passcode title | 20 pt Regular (est.) | new `lockPadTitle` (local token until core adds it) |
| Passcode digit | 36 pt Regular (est.) | local |
| Passcode letters | 10 pt SemiBold, tracking +2 | local |
| Live activity primary value | 28-34 pt SemiBold, tabular figures | local, per template |

Text scaling: everything except the clock and the passcode keys follows `Theme.textScale`. The
clock is shrunk only if it would not fit in `screenWidth - 2 x 16` (long 12-hour strings at large
text sizes).

### 2.3 Springs

Use `SpringValue` / `SpringBehavior` with these presets. `(r, d)` = response in seconds, damping
fraction.

| Motion | Spring | Motion preset |
|---|---|---|
| Lock layer follow-up / unlock flight / cover sheet settle | (0.35, 0.90) | `Motion.snappy` |
| Passcode pad cross-fade | (0.35, 0.90) | `Motion.snappy` |
| Wrong-passcode shake | (0.22, 0.32), start offset +22 pt, start velocity -2600 pt/s | existing |
| Banner entry | (0.42, 0.78) (est.) small overshoot of 2-4 pt | new local `bannerIn` |
| Banner exit | (0.30, 1.00) (est.) inherits finger velocity | new local `bannerOut` |
| Stack expand / collapse | (0.42, 0.82) (est.) | close to `Motion.standard` |
| Row swipe (reveal / snap back / clear) | (0.35, 0.90) | `Motion.snappy` |
| Long look open / close | (0.36, 0.82) open, (0.30, 1.00) close (est.) | local |
| Quick control press scale | (0.50, 0.70) | `Motion.bouncy` |
| Home indicator hint bounce | (0.40, 0.55) (est.) | local |
| Content updates inside a live activity | crossfade + spring (0.40, 0.90), total under 2 s | local |

Reduce Motion (`ShellState.reduceMotion`): slides become crossfades of `Motion.normal` ms; the
shake becomes a 2-step 6 pt nudge; overshooting springs get damping 1.0; scale "bumps" are
dropped. Gesture tracking itself stays 1:1.

### 2.4 Gesture conventions

- Drag threshold `Theme.edge.dragThreshold` (6 pt) before any drag claims the finger.
- **Axis lock:** after the threshold, a recognizer owns the finger only if the movement is within
  its axis cone: vertical recognizers require `|dy| > 1.2 x |dx|`, horizontal ones
  `|dx| > 1.2 x |dy|` (est.). The losing recognizer must not take or keep the grab.
- Release velocity = EdgeSwipeArea rule: 0 if the finger rested more than 80 ms before lifting.
- Flick decision: `Motion.project(distance, velocity)` (deceleration 0.998) compared to a
  fraction of travel, plus an absolute velocity escape (given per gesture).
- Rubber band beyond limits with `Motion.rubberBand(offset, dimension)` (c = 0.55).

---

## 3. Lock screen layout

### 3.1 Vertical layout (FP4, portrait only)

All y values from the top of the screen. The lock screen ignores rotation.

| Element | Frame / anchor | Notes |
|---|---|---|
| Status bar | 0..44 | owned by statusbar; while locked shows carrier/network on the left instead of the time (see 18, task SB-1) |
| Lock glyph (optional) | centred, y 50..72, 22 pt glyph | only once biometric/trusted unlock exists (P2); closed padlock, animates open when authenticated |
| Inline accessory / date line | centred, top 76, height 26 | date ("Monday 1 June") or date + one inline accessory ("Mon 1 · 18°") |
| Clock | centred, top 98 (est.), cap height ~78 pt, block height ~92 pt | 108 pt; bottom ~ 190 |
| Accessory row | centred, top 204 (est.), height 72 | up to 4 slots (see 3.3); omitted when empty |
| Free area | from accessory bottom + 24 (or clock bottom + 24) down to the list | wallpaper subject shows through |
| Content list (live activities, now playing, notifications) | bottom-anchored, bottom edge at 723 (= 851 - 128) | grows upward; when it would pass the free-area top it becomes scrollable and fades out under a 24 pt mask at its top edge |
| Focus / Do Not Disturb pill | centred, 8 pt above the list top (or at 691 when the list is empty) | 30 pt tall capsule (see 3.4) |
| Quick controls | 50 pt circles, centres x = 71 and x = 322, centre y = 774 | flashlight left, camera right |
| Home indicator | centred, 134 x 5, bottom margin 8 | |

On taller/shorter devices keep the top block anchored to the status bar and the list/controls
anchored to the bottom; the free area absorbs the difference.

### 3.2 Clock and date

- Text: `Clock.time` (12/24 h from `Clock.use24h`), `Clock.longDate`. Never `new Date()`.
- Colour: `Theme.onWallpaper` for the clock, `Theme.onWallpaperSecondary` (white 72 %) for the
  date. Legibility comes from the existing top scrim (black 26 % light / 42 % dark, 300 pt tall,
  fading to transparent). Optional "vibrant" look: clock drawn at 92 % white with a 1 pt
  white 20 % inner highlight (est.); never a hard drop shadow.
- Minute change: digits that change crossfade in place over 300 ms (est.) with a 6 pt upward
  drift; unchanged digits do not move (tabular figures keep widths stable).
- While the passcode pad is shown the clock block moves up 36 pt and fades with `padShown`
  (existing behaviour, keep).
- While charging and for 4 s after the charger is connected (est.), the date line is replaced by
  a charging line: bolt glyph (own SVG, 14 pt) + "Charging, 82 %" (`Battery.level`), crossfading
  back to the date afterwards. Fully charged: "Charged". A tap on the clock while charging shows
  it again for 4 s.

### 3.3 Accessories (lock-screen widgets)

Three families, monochrome "vibrant" rendering (white with opacity levels on the wallpaper, no
colour, no opaque backgrounds except a white 14 % disc/rounded-rect behind circular and
rectangular ones):

| Family | Size on a 393 pt screen | Placement |
|---|---|---|
| Inline | 234 x 26 | one, in the date line after the date (or replacing the weekday) |
| Circular | 72 x 72 | in the accessory row, takes 1 slot |
| Rectangular | 160 x 72 | in the accessory row, takes 2 slots |

- Row: 4 slots of 72 pt with 16 pt gaps (row width 336 pt, centred). A rectangular accessory spans
  2 slots (160 = 2 x 72 + 16). Max content: 4 circular, or 2 rectangular, or 1 rectangular + 2
  circular.
- Inner margin of an accessory: 6 pt (est.; tighter than home-screen widgets).
- Tap on an accessory opens its app (after unlock, see 4.6). No other gestures.
- Content in Tessera comes from the widgets module (task WG-1): battery (ring gauge), next
  calendar event (rectangular, 3 lines), weather (temperature + glyph), alarm (next alarm time),
  world clock. Configuration: Settings key `lockscreen.accessories` (list of ids, max 4 slots).
- Accessories hide (fade + 12 pt up) while the passcode pad is shown, like the clock.

### 3.4 Status capsules under the clock

- **Do Not Disturb pill**: shown while `ShellState.doNotDisturb`; capsule height 30, padding 12 pt
  horizontal, material `ultraThin` on the lock wallpaper, moon glyph (own SVG, 14 pt) + "Do Not
  Disturb" (13 pt SemiBold), optional "until 07:00" (13 pt Regular, secondary) when the schedule
  ends it. Tap: no action on the lock screen (est.); long press opens the control-center style
  focus toggle (P2).
- **Silenced count**: when notifications arrived silently during Do Not Disturb, the pill text
  becomes "Do Not Disturb · 3 silenced" (est.).

### 3.5 Quick controls (flashlight, camera)

Existing behaviour is correct in spirit; normative details:

- 50 pt circle; idle fill black 45 % + white 22 % veil, 0.5 pt white 18 % edge; glyph 22-24 pt white.
- Active (flashlight on): white fill, glyph `#1C1C1E`.
- Activation needs a press-and-hold of 400 ms (pocket safety). While held the button scales to
  1.16 on `Motion.bouncy`; at 400 ms: haptic impact heavy, a pop (1.16 -> 1.0 with -2.2/s start
  velocity), action fires. Release before 400 ms: small pop, no action.
- A drag that starts on a quick control cancels the hold and belongs to the lock gesture.
- Camera: opens the camera (after authentication when a passcode is set; see 4.7 for the swipe
  path).
- P2: user-chosen controls (any control-center control) via Settings `lockscreen.controls`
  (`["flashlight","camera"]` default; empty slot allowed).

### 3.6 Now playing platter

Shown at the top of the content list (above notifications, below live activities with a higher
relevance) whenever `Media.hasPlayer`.

| Part | Spec |
|---|---|
| Size | `platterWidth` x 148 pt (est.) expanded; 72 pt compact (art + titles + play button) when there are 3+ notifications (est.) |
| Art | 56 x 56 pt (est.), radius 10, top-left at padding 14 |
| Title / artist | 15 pt SemiBold / 15 pt Regular secondary, single line each, ellipsis |
| Output button | 28 pt circle top-right ("Play on" / cast glyph, own SVG), opens output picker (P2) |
| Scrubber | full inner width, 6 pt tall track (white 20 %), fill white 80 %, grows to 10 pt while dragged; elapsed left / remaining right below, 12 pt tabular |
| Transport | previous, play/pause, next: 44 pt hit targets, glyph 28 pt (play/pause 34 pt), centred row |
| Background | material `regular` (light/dark aware) or artwork-tinted dark material (est.) |

Tap on the art/titles opens the media app (after unlock). Swipe left reveals "Clear" (hides the
platter until the player changes track or restarts, est.).

### 3.7 Notification area on the lock screen

**Recent vs history.** Every notification has a `seen` flag. On every successful unlock all
notifications listed on the lock screen become seen (move to history). Notifications posted while
unlocked are seen as soon as their banner has been shown or the user opened the cover sheet
(est.). The lock screen shows **recent** (unseen) notifications only; history appears when the
user scrolls the list upward (see 11.3).

**Display modes** (Settings `notifications.lockDisplay`, default `stack`; pinch on the list
switches: pinch in = more compact, pinch out = more open):

| Mode | Appearance | Tap |
|---|---|---|
| `count` | one capsule at the list bottom: "3 Notifications" (15 pt SemiBold) on `ultraThin` material, 36 pt tall | turns into `list` until the next lock |
| `stack` | all recent notifications in one pile: newest on top, up to 2 layers peeking below (6.2), plus a "+N" count capsule (13 pt) at the right of the pile when N > 3 (est.) | expands the pile into `list` until the next lock |
| `list` | app groups (section 6) listed newest group first, each group itself a stack | per group |

**Order.** Live activities first (by relevance score, then start time), then now playing, then
notifications: groups ordered by their newest member, newest group at the top of the list (nearest
the clock). Because the list is bottom-anchored, a new arrival appears at the list top position,
the older ones slide down and the list grows upward (est.: the reference platform anchors at the
bottom; we keep newest-on-top so the order is the same in banners, lock screen and cover sheet).

**Arrival animation (screen on).** New platter fades from 0 and scales 0.92 -> 1.0 on
(0.42, 0.82) at its target slot while existing platters move with the same spring. An update to an
existing group (same app) replaces the top card in place: content crossfade 200 ms + a 1.0 -> 1.02 -> 1.0
"bump" (est.). Screen off: the screen wakes (power module via `ShellState.requestWake`) and the
list is already laid out (no animation) except the new platter, which plays its entry once the
display is lit.

### 3.8 Lock screen states

| State | Visible | Transitions out |
|---|---|---|
| `resting` | everything in 3.1 | drag in unlock zone -> `lifting`; tap empty -> `hint`; drag on list -> list scroll; drag left/right on empty area -> `sideSwipe` |
| `lifting` | layer follows finger (no passcode); with a passcode the cover (lock content) follows 1:1 while the wallpaper blurs in place and the pad fades in under it (`lock-swipe-to-passcode.md`) | release: commit -> `exiting` / cover keeps going to the top -> `pad`; cancel -> `resting` |
| `pad` | passcode pad on blurred wallpaper | correct code -> `exiting` (pad fades, home zooms in); Cancel / drag down / 10 s idle / screen off -> `resting` |
| `exiting` | layer flying up (or, from the pad, pad and wallpaper fading), home zooming in | gone -> unlocked (`locked = false`, `lockProgress` 0) |
| `expanded` | long look over a blurred lock screen | dismiss -> `resting` |
| `hint` | home indicator bounces, "Swipe up to unlock" label | after 2.5 s -> `resting` |
| `sideSwipe` | layer slides horizontally revealing camera (left) or today widgets (right) | see 4.7 |
| `cover` (unlocked) | same visuals without auth, positioned by the cover-sheet spring | see 11 |

---

## 4. Unlocking: gesture, animation, passcode

### 4.1 Unlock gesture

- **Where:** an upward drag that starts in the `unlockZone` (bottom 80 pt, full width; this
  includes the quick-control row and the home indicator). A vertical drag that starts on the
  notification list scrolls the list (revealing history, 11.3) and never unlocks. A vertical drag
  that starts on empty wallpaper above the list (and below the clock) also scrolls/reveals
  history (est.; matches the reference behaviour where the middle of the screen pulls up older
  notifications). Horizontal drags never start the unlock (axis lock, 2.4).
- **No passcode:** the whole lock layer (wallpaper, clock, list, controls) follows the finger 1:1
  upward. Pulled down: rubber band with dimension 0.2 x screen height.
  `ShellState.lockProgress = lift / height`.
- **Passcode set:** superseded by `lock-swipe-to-passcode.md`: the lock content (the cover)
  follows the finger 1:1 and, on a commit, keeps going up and off on a spring that starts at the
  finger's speed; the wallpaper stays and blurs in place, the pad fades in underneath.
  `lockProgress` stays 0 until the code (or a face match) is accepted.
- **Travel:** `travel = 0.4 x screen height` (340 pt on FP4).
- **Release** (both paths, `lock-swipe-to-passcode.md` 2.4): commit when `v > -250 pt/s` **and**
  `d >= 24` **and** `Motion.project(d, v) >= 0.2 x height` (170 pt) (est.). Commit without
  passcode = unlock flight; with passcode = the cover continues to the top (`Motion.snappy`, release
  velocity).
- **Cancel:** spring back to rest with the finger velocity (`Motion.snappy`).
- Haptics: none during the drag; none on success (est.; the reference platform is silent here).

### 4.2 Unlock animation and coupled motion

- The layer flies to `y = -(height + 80)` on `Motion.snappy` starting at the release velocity.
- Coupled: the home screen behind scales 1.10 -> 1.00 and fades in 0 -> 1 over the same progress
  (wallpaper module derives this from `lockProgress`; home screen icons may additionally zoom from
  1.15 with a 0.04 s per-row stagger, homescreen task HS-1, P2).
- `locked` turns false only after the layer has left (existing rule, keep until core adds
  `unlocking`).
- After unlock: `NotificationStore.markAllSeen()`; then run the pending launch/action (4.6).

### 4.3 Passcode pad layout (FP4)

Background: the lock wallpaper blurred (radius 40 pt est.) and darkened by black 38 % (light) /
50 % (dark), crossfading in with `padShown`. Use a local blur of the lock wallpaper item (the lock
layer is not in `Backdrops.underlay`; do not sample the underlay).

| Element | Frame | Notes |
|---|---|---|
| Title "Enter Passcode" | centred, top 118 (est.) | 20 pt Regular white |
| Dots row | centred, top 154, dot 13 pt, gap 24 pt centre-to-centre (est.) | empty: 1.5 pt white ring; filled: white disc; variable-length: grows from 4 |
| Message line | centred, top 178, 13 pt secondary | failures / lockout countdown |
| Keypad grid | 3 x 4, keys 78 pt circles, column gap 24 pt, row gap 16 pt (est.); grid width 282; top 250 (est.) | last row: empty, 0, empty (OK key at left for variable length) |
| Key face | white 20 % fill, 0.5 pt white 12 % edge; digit 36 pt; letters 10 pt SemiBold +2 tracking under digits 2-9 | "1" has no letters but keeps the same baseline |
| Bottom row | y centre 790 (est.): "Emergency" left (x 40), "Cancel" / "Delete" right (x 353 right edge) | 17 pt Regular white, 44 pt hit area |

"Emergency" opens the emergency dialer when the telephony integration provides one; hide it
otherwise. "Cancel" when no digit typed, "Delete" when at least one digit typed (removes one).

### 4.4 Passcode behaviour

- Keys fire on **touch-down**; the key face brightens to white 55 % instantly and fades back over
  320 ms after release. Digit/letter colour inverts to `#1C1C1E` while pressed.
- Optional click/tick on key press: `Haptics.selection()` only when keyboard feedback is enabled
  (`Keyboard.clicksEnabled` or a new `LiveSettings` flag), otherwise silent (est.).
- Fixed length (record length or 6): the code auto-submits on the last digit; keys disable while
  verifying (`LockAuth.busy`), keypad opacity 0.4.
- Wrong code: `Haptics.notification(Error)`, dots shake (spring 2.3), entry clears 380 ms later,
  message shows "N failed passcode attempts".
- Lockout schedule (keep current Tessera values): after 5 failures 30 s, then 1 min, 5 min,
  15 min, 60 min (capped). While locked out the title becomes "Phone Unavailable" (est. wording,
  Tessera's own), the message "Try again in 4 min", keys disabled at 40 % opacity. The countdown
  ticks every second (minutes when >= 60 s).
- Correct code: `Haptics.notification(Success)` is optional (Tessera keeps it); the dots stay
  filled while the pad and wallpaper fade and the home screen zooms in (`lock-swipe-to-passcode.md` 2.6).
- Drag down on empty pad space (not on a key, not in the status bar strip) pulls the cover back in
  from the top 1:1; release with `v >= 250 pt/s` downward, or `d >= 24` and a projection of at
  least 170 pt, returns to the lock screen, else the cover springs back up.
- Cancel slides the cover back down (`Motion.push`); 10 s without a touch does the same (est.).
- Screen off closes the pad at once (no animation) and forgets typed digits; failures persist
  across re-locks.

### 4.5 Wake, sleep and re-lock

- Wake (power key, notification, call, live activity alert): the lock screen is already in
  `resting`; the display ramps on (power module). The lock content does not animate in (est.), only
  arriving platters do.
- Re-lock (power key or auto-lock): any banner, long look, expanded group, pad and cover-sheet
  state is dropped; the stack display mode returns from a tapped-open `list` to the configured
  mode; scroll position resets to the bottom (recent).
- Tap on an empty area of the lock screen (state `hint`): the home indicator lifts 12 pt and
  springs back (0.40, 0.55), and "Swipe up to unlock" (15 pt Regular, white 72 %) fades in 16 pt
  above the indicator for 2.5 s (est.).

### 4.6 Pending launch and actions after unlock

Anything on the lock screen that leads into the system (tap a notification, swipe right on it,
tap a live activity, tap an accessory, tap now-playing art, camera button, an action with
`authenticationRequired`) follows one rule:

1. The originating module sets `ShellState.pendingLaunchAppId` (and, for an action, keeps
   `{id, key}` privately or in the store) and calls the lock screen's `requestUnlock(0)` (through
   `Registry` object `lockscreen` or by setting a store flag the lock screen observes).
2. The lock screen shows the pad if a passcode is set, otherwise starts the unlock flight
   directly.
3. After a successful unlock the lock screen launches `pendingLaunchAppId` (with the launch zoom
   from the tapped platter's icon rect written to `launchOrigin` by the originator), then clears it.
   A pending notification action is invoked after the launch decision.
4. Cancelling the pad clears `pendingLaunchAppId` and drops pending actions.

Non-authenticated actions (no `authenticationRequired`) run immediately while locked and the row
animates out if the action dismisses the notification.

### 4.7 Side swipes (P2)

- **Swipe left on empty lock area** (not on a platter): the lock layer slides left 1:1 revealing
  the camera surface behind it; release past 50 % width (projected) opens the camera, else spring
  back. Until the compositor can show an app over the lock screen in a restricted mode, the
  commit path is "unlock (passcode if set) then launch camera" (core request: secure camera
  surface).
- **Swipe right on empty lock area:** reveals a "today" column of widgets (widgets module). P2.

---

## 5. Notification platter (card) anatomy

### 5.1 Metrics (list rows, banners, cover sheet)

```
 |<-14->[icon 38][10][title ............ 13pt time]<-14->|
 |              [ ][  ][body line 1 ................]     |
 |              [ ][  ][body line 2..4 ..........][thumb] |
 |<-14 padding all sides; radius 22 ----------------------|
```

| Item | Spec |
|---|---|
| Width | `platterWidth` (371) |
| Padding | 14 pt all sides |
| App icon | 38 pt tile, top-left at (14, 14); vertically centred instead when the card is a single text line (est.) |
| Text column | x = 14 + 38 + 10 = 62 to width - 14 (minus thumbnail reserve) |
| Title | 15 pt SemiBold, 1 line, ellipsis; primary label colour |
| Timestamp | 13 pt Regular secondary, trailing, baseline-aligned with title, min 8 pt gap |
| Body | 15 pt Regular, up to 4 lines collapsed (est.), ellipsis at the end of the 4th; unlimited in the long look |
| Thumbnail | 38 x 38 pt (est.; Tessera uses 44), radius 8, right-aligned at the top of the body area; never replaces the app icon |
| Communication style | when a picture is a sender avatar (hint `sender-image` / category `im.received`): the avatar (38 pt circle) replaces the app icon and a 16 pt app icon badge sits at its bottom-right (est.) |
| Min height | 68 pt (14 + 40 + 14) |
| Background | material `regular` with 0.5 pt edge (`Theme.separator`); on the cover sheet the same material (no separate "dark" style once 11 lands) |
| Pressed state | scale 0.97 on (0.25, 0.9) while a finger is down and no drag started (est.) |

### 5.2 Content rules

- Title fallback: summary; if empty, app name. Body may be empty (title-only card, 1 line).
- App name is not repeated on the card (the icon identifies the app), except as the group header
  and in the long look header.
- Timestamp: "now" (< 60 s), "5m ago", "2h ago", then the clock time for today ("09:41") and
  weekday/date beyond today ("Yesterday", "Mon", "3 Jun") (est.). Updates once a minute with `Clock`.
- Markup: plain text (existing Tessera rule).
- **Previews:** setting `notifications.previews` = `always` | `whenUnlocked` (default) |
  `never`. When hidden: title = app name, body = "Notification" (or the app's hidden-preview
  hint, `x-tessera-hidden-body` hint, est.), thumbnail hidden. `whenUnlocked` reveals on the
  cover sheet and in banners, hides on the locked lock screen. Bool values in old configs map
  `true -> always`, `false -> never`.
- Urgency: critical (fdo urgency 2) and time-sensitive cards show a small tag above the title:
  "Urgent" for critical, "Time-sensitive" for time-sensitive (12 pt SemiBold; `Theme.red` /
  `Theme.orange` text) (est.). Low urgency (0) never bannerises and never wakes the screen.

### 5.3 Platter in a stack

Only the top card is fully drawn; peek layers are blank platter shapes (no content) of the same
material, see 6.2.

---

## 6. Grouping and stacking

### 6.1 Grouping keys

- Default group = app (`appId`, falling back to app name).
- Thread groups (P1): a notification with hint `x-tessera-thread` (string) or fdo `category`
  `im.received` with a sender in the summary may form its own group inside the app: group key =
  `appId + "/" + thread`. Same-thread notifications stack together; different threads of one app
  are separate groups. Use sparingly: chat conversations, separate mail accounts.
- A group of exactly one notification is drawn as a plain card.

### 6.2 Collapsed stack

| Part | Spec |
|---|---|
| Top card | newest notification of the group, full card |
| Peek layer 1 | same shape, horizontal inset 10 pt each side (est.), 8 pt visible below the top card, opacity 0.75 of the material (est.) |
| Peek layer 2 | inset 20 pt each side, 8 pt below layer 1, opacity 0.5 (est.) |
| Max layers | 2 (groups of 3+ show 2, of 2 show 1) |
| Stack height | top card height + 8 x layers |
| Count hint | none on the card; the group header shows it when expanded |

Tessera today: peek gap 9, insets 12/24: within tolerance, adjust to the table.

### 6.3 Expand / collapse

- **Expand:** tap anywhere on a collapsed stack (not a swipe). A header (6.4) fades in above, the
  cards slide from their stacked positions to their list positions with one spring (0.42, 0.82);
  older cards fade 0 -> 1 during the first 40 % of progress; content below the group moves down
  with the same spring. Haptic `selection()`.
- **Collapse:** "Show less" in the header, or collapsing happens automatically on re-lock and
  when the cover sheet closes. Reverse animation, interruptible.
- An expanded group keeps its state while new notifications for it arrive (the newcomer enters
  at the top of the group).

### 6.4 Expanded group header

| Part | Spec |
|---|---|
| Height | 36 pt (est.), 8 pt above the first card |
| App name | left, 20 pt SemiBold, `onWallpaper`, single line |
| "Show less" pill | right group, 28 pt tall capsule, 12 pt horizontal padding, 13 pt SemiBold, `ultraThin` material |
| Clear button | 28 pt circle with a cross glyph (own SVG, 12 pt), 8 pt right of "Show less". First tap: morphs (width spring 28 -> ~64 pt) into a "Clear" capsule; second tap within 3 s clears the group with each card sliding out right-to-left staggered 30 ms (est.); otherwise it shrinks back |

Tessera today: uppercase caption app name, "Show Less" and "Clear All" pills: change to the table.

---

## 7. Gestures on notifications

All row gestures apply to platters in the lock screen list, the cover sheet and (where noted)
banners. Gestures must win over shell gestures underneath (home pager, search pull, unlock zone
outside the 80 pt strip) through the axis lock in 2.4 and handler grab permissions that refuse
take-over by underlying handlers.

### 7.1 Tap

| Target | Unlocked / cover sheet | Locked |
|---|---|---|
| Single card / top card of an expanded group | open the app (launch zoom from the icon), notification dismissed (`activate`) | pending launch + unlock (4.6) |
| Collapsed stack | expand the stack | expand the stack |
| Live activity | open its app | pending launch + unlock |

### 7.2 Swipe left: reveal

- The card follows the finger 1:1 to the left; dragging right of rest rubber-bands (dimension =
  card width).
- Revealed actions sit behind the card's trailing edge, right aligned, each the card's height
  (min 56, max 96 pt, vertically centred, est.), width 72 pt, 8 pt gap, radius 22:
  **"Options"** and **"Clear"**. Both use the platter material (not solid colours) with 15 pt
  SemiBold primary text (est.). Reveal width = 2 x 72 + 2 x 8 = 160 pt.
- Buttons fade/scale 0.8 -> 1.0 with the swipe progress over the first 50 % of the reveal width.
- Release:
  - projected offset < -0.6 x card width, or offset < -0.55 x width -> full swipe clear (7.3);
  - else projected offset < -0.5 x reveal width -> settle open at -160 (`selection()` haptic);
  - else spring back to 0.
- Revealed state: tap on the card or on empty space closes it; starting another swipe on a
  different row closes this one; scrolling the list closes it.
- On a collapsed stack the swipe moves the whole stack (all layers) and "Clear" clears the group
  as it was when the swipe started (existing Tessera rule, keep).

### 7.3 Full swipe clear

- Threshold while dragging: offset < -0.6 x card width (est.). Crossing it: the "Clear" button
  stretches to fill the revealed width (spring), "Options" fades out, haptic `impact(Light)`;
  crossing back: reverses with `selection()`.
- On release past the threshold the card slides off to the left (spring with the finger
  velocity), its slot collapses with (0.42, 0.82), then the store is told (`dismiss`).

### 7.4 Swipe right: open

- Card follows 1:1 to the right with resistance (rubber band dimension 0.5 x width, est.); an
  "Open" label (15 pt SemiBold) appears behind the leading edge.
- Release past projected 0.35 x width (est.): behaves like a tap (7.1); else spring back.

### 7.5 Long press: expanded notification

- Press-in: from 150 ms the card scales towards 0.97; at 500 ms (est.) `impact(Medium)` and the
  long look opens from the card's frame (section 8).
- Movement > 6 pt before 500 ms cancels the press (it becomes a drag).
- On a collapsed stack the long look shows the top notification (est.).

### 7.6 Options menu

Tapping "Options" opens a menu platter anchored to the revealed buttons (8 pt below the card, or
above it if it does not fit), width 250 pt (est.), rows 44 pt, 17 pt Regular, separators 0.5 pt,
material `thick`, radius 14 (est.), scale-in from 0.9 with (0.30, 0.85):

| Row | Effect |
|---|---|
| Mute for 1 hour | `NotificationStore.setMuted(appId, now + 1 h)` |
| Mute for today | muted until 00:00 local time |
| Turn off | sets `notifications.apps[appId].allow = false` after a confirmation row ("Turn Off All Notifications" in red) |
| Notification settings... | opens Settings at the app's notification page (after unlock) |
| (when muted) Unmute | clears the mute |

Muted apps: notifications still listed (quietly), no banners, no wake, no sound; a small muted
bell glyph (own SVG, 12 pt) after the timestamp (est.).

### 7.7 Scrolling the list

- Vertical drags on the list scroll it (Flickable, `StopAtBounds` at the bottom, rubber band at
  the top end when history is empty showing "No Older Notifications").
- A vertical drag that starts on a card scrolls; the card's horizontal handler must give up when
  the vertical cone wins and vice versa.

---

## 8. Expanded notification ("long look")

Opened by long press (7.5), by pulling a banner down (10.4) or, while unlocked, by a long press on
a cover-sheet card.

| Part | Spec |
|---|---|
| Backdrop | everything behind blurred (radius 30 pt est.) and dimmed with black 25 % (est.); software renderer: `Theme.dimmer` only |
| Card frame | `platterWidth`, starts at the origin card's frame and springs to its target: top = origin top if the whole card + action menu fits above `screenHeight - 24`, else moved up; never above `safeArea.top + 8` |
| Card header | 14 pt padding; app icon 20 pt + app name 13 pt SemiBold secondary + timestamp; close button 28 pt circle (cross glyph) at top-right |
| Card content | title (17 pt SemiBold), full body (17 pt Regular, unlimited, scrolls inside the card if taller than 60 % of the screen), picture full width (aspect preserved, max height 240 pt, radius 12) |
| Action menu | separate platter 8 pt below the card, same width, material `thick`, radius 14; rows 44 pt (label left 17 pt Regular, optional icon right 20 pt), 0.5 pt separators; destructive actions in `Theme.red`; text-input action shows a field (P2) |
| Open motion | (0.36, 0.82) from the origin frame; menu rows fade in staggered 20 ms (est.) |
| Dismiss | tap backdrop, close button, swipe the card up (follows finger, release past 30 % or flick), or pick an action; motion (0.30, 1.0) back to the origin frame (or off the top for banners) |
| Tap card body | opens the app (like 7.1) |

---

## 9. Notification actions

- Source: fdo actions (key/label pairs). `default` is the tap action, never a button.
- Up to 4 buttons are shown (the reference recommends at most 4); extra actions are dropped with a
  warning in the log (est.).
- Action hints (Tessera extension, optional): `x-tessera-action-destructive` (list of keys) ->
  red; `x-tessera-action-auth` (list of keys) -> requires unlock first (4.6); `inline-reply`
  key (fdo "inline-reply" capability) -> text-input action (P2: field + "Send" in the long look,
  `NotificationReplied` signal).
- Invoking: `NotificationStore.invokeAction(id, key)` (ActivationToken + ActionInvoked, then close
  unless resident). The row/banner animates out on close.
- Feedback: `selection()` on tap of an action row (est.).

---

## 10. Banners

### 10.1 When a banner is shown

Shown for a notification that passed delivery policy (12) when **all** hold: unlocked, cover
sheet closed and not being pulled, the notification's app is not the foreground app, setup is
complete. While locked the lock screen list shows the arrival instead (3.7). Low urgency never
bannerises. Muted apps / Do Not Disturb (unless critical) never bannerise.

### 10.2 Layout

| Part | Spec |
|---|---|
| Frame | x = 11, width `platterWidth`, rest top y = `safeArea.top + 4` (48 pt on FP4), below the status bar and the waterdrop |
| Content | exactly the platter of 5.1 (4 body lines max) |
| Material | `regular` with a soft shadow: black 18 %, blur 24, y-offset 6 (est.) |
| z | banners slot (65), above the status bar |

### 10.3 Motion

- **Entry:** from `y = -(height + 24)` to rest on `bannerIn` (0.42, 0.78), slight overshoot; scale
  0.96 -> 1.0 and opacity 0 -> 1 over the first 30 % (est.). Haptic per 14.
- **Exit (timeout or programmatic):** to `-(height + 24)` on `bannerOut` (0.30, 1.0).
- **Replacement:** a newer banner of a different group: the current one exits; the new one starts
  its entry 80 ms later (overlap allowed). Same group (same app/thread) or `replaces_id`: update
  in place (crossfade 200 ms + bump 1.0 -> 1.02 -> 1.0), dwell timer restarts.

### 10.4 Gestures

| Gesture | Behaviour |
|---|---|
| Drag up | card follows 1:1; release with projected offset < -0.5 x height or offset < -0.45 x height or `v < -500 pt/s` -> exit with finger velocity, `impact(Light)`; the notification stays in the lists |
| Drag down | rubber band (dimension 120); after 24 pt pulled (or release `v > 400 pt/s`) the long look (8) opens from the banner frame; below that it springs back |
| Tap | open the app (launch zoom from the banner icon), banner exits |
| Long press (500 ms) | long look |
| Swipe left/right | none on banners (est.) |
| Tap outside an opened long look | closes it and the banner |

All banner gestures must win over anything below the banner (home screen pager, search pull,
app content) once the finger started on the banner.

### 10.5 Dwell and queue

- Temporary banners (default) leave after 5 s; 2x when expanded, 3x for critical; never while a
  finger is down on them.
- Persistent banners (per-app setting `notifications.apps[appId].bannerStyle = "persistent"`)
  stay until swiped, tapped or acted on.
- At most one banner visible. Banners that arrive while one is visible replace it (10.3); banners
  that arrive while banners cannot show are not queued (they are in the lists).
- Locking, opening the cover sheet, or `ncProgress > 0.02` drops the banner.

---

## 11. Notification Center (cover sheet) and history

### 11.1 Model

The Notification Center is the lock screen shown while unlocked: same wallpaper (lock variant),
clock, date, accessories, live activities, now playing, notification list, quick controls and
home indicator; no lock glyph, no passcode, no unlock zone (the bottom swipe closes instead).
Previews are always revealed (unlocked). The quick controls work without authentication.

Implementation split (ownership): the `notifications` module keeps the open/close gesture and
writes `ncOpen`/`ncProgress`, plus a continuous `ShellState.ncShown` (0..1, new core property,
task CORE-2). The `lockscreen` module draws the sheet when `locked || ncShown > 0`, positioned at
`y = -(1 - ncShown) x height` while unlocked, and uses `NotificationStore` for the list.

### 11.2 Open and close

- **Open:** drag down from the top edge strip (`Theme.statusBarHeight` tall), x in 0..55 % of the
  width (existing arbitration with the control center at 55..100 %). The sheet's bottom edge sits
  at the finger (1:1, travel = screen height). Release: open when `d > 0.25 x height` or
  projected `> 0.4 x height`, or `v > 300 pt/s` downward (est.); `impact(Light)` when it commits
  short of fully open. Spring `Motion.snappy` with the finger velocity.
- **Behind the sheet:** home/app stays put; no blur or zoom (the sheet is opaque wallpaper).
- **Close:** swipe up from the bottom edge (bottom 24 pt home strip or the 80 pt unlock zone): the
  sheet follows 1:1 upward; release past 25 % / projected 40 % / `v < -300 pt/s` closes, else
  springs back. A tap on empty wallpaper also closes (Tessera keeps its existing behaviour).
- Pressing home (`ShellState.goHome()`) closes it; locking turns it into the lock screen in place
  (no animation).
- While locked the top-left pull does nothing (the cover is already shown) (existing).

### 11.3 History section

- Below the recent notifications (i.e. revealed by scrolling the list upward/past its top):
  header "Notification Center" (20 pt SemiBold white) left, clear button right (28 pt circle with
  cross glyph). First tap: morphs into a "Clear" capsule (width spring); second tap within 3 s
  clears all history; long press on the circle (500 ms): menu with "Clear All Notifications"
  (clears recent too) (est.).
- History items are listed in app groups like the list mode, newest first.
- When there is no history: "No Older Notifications" (15 pt SemiBold, white 60 %) centred in the
  revealed space, only while the user pulls the list up.
- Lock screen: the same gesture (drag up on the list or the middle area) reveals history; the
  clock and accessories stay fixed; the list scrolls under a 24 pt fade mask at its top edge.

### 11.4 Empty states

- Lock screen with no recent notifications, no live activity and no media: the list area is
  empty wallpaper (no "No notifications" text).
- Cover sheet with nothing at all: same, plus "No Older Notifications" when pulling up.

---

## 12. Delivery policy

### 12.1 Interruption levels (mapped from fdo hints)

| Tessera level | Source | Listed | Banner | Wake screen | Sound/haptic | Breaks Do Not Disturb |
|---|---|---|---|---|---|---|
| passive | urgency 0 (low), or hint `x-tessera-interruption=passive` | yes | no | no | no | no |
| active (default) | urgency 1 | yes | yes | yes (locked) | yes unless `suppress-sound`/silent | no |
| time-sensitive | hint `x-tessera-interruption=time-sensitive` | yes | yes | yes | yes | yes (setting `focus.allowTimeSensitive`, default on) |
| critical | urgency 2 | yes | yes, 3x dwell | yes | yes, even when muted/silent | yes |

Transient notifications (fdo `transient`) are banner-only (existing).

### 12.2 Do Not Disturb and mutes

- With `ShellState.doNotDisturb`: passive/active notifications are listed silently (no banner,
  no wake, no haptic); time-sensitive and critical pass. The lock screen shows the pill (3.4).
- Timed mute per app (7.6) works the same way for that app.

### 12.3 Scheduled summary (P2)

- Settings `notifications.summary = {enabled, times: ["08:00","18:00"], apps: [...]}`.
- Passive/active notifications of summary apps are held (listed only in history) until the next
  summary time; then one **summary platter** is posted: title "Your summary" + time range, the top
  3 notifications' titles as bullet lines, a row of up to 6 app icons (20 pt) with a "+N" count;
  height up to 220 pt (est.). Tap expands into the held groups.

---

## 13. Live activities

A live activity is a short-lived (minutes to hours) glanceable card for something in progress: a
timer, a delivery, a ride, a sports score, an ongoing call, navigation, a download, a recording.
Tessera generalises it with a small set of templates rendered by the shell (apps cannot ship
custom views).

### 13.1 Data model and API

`LiveActivityStore` (C++ singleton in `modules/services`, so lockscreen, notifications and
statusbar can all read it) with a D-Bus interface `org.tessera.LiveActivities1` on the session bus
(mock: in-process only).

| Field | Type | Notes |
|---|---|---|
| `id` | uint | assigned |
| `appId`, `appName`, `iconName` | string | as notifications |
| `template` | `progress` / `timer` / `score` / `call` / `media` / `generic` | 13.3 |
| `attributes` | map | static for the lifetime (e.g. shop name, team names) |
| `state` | map | dynamic (e.g. status text, value, progress 0..1, `endTime`, `paused`) |
| `relevance` | double 0..1 | order on lock screen / which one gets the compact slot |
| `staleTime` | epoch ms, optional | after it, `stale = true` |
| `accent`, `background` | colour, optional | text/glyph accent; background only for the lock presentation |
| `actions` | up to 2 `{key, label, icon}` | buttons (pause/resume, cancel, call back...) |
| `phase` | active / stale / ended | |
| `dismissAt` | epoch ms | for ended activities |

D-Bus methods: `Start(app_id, template, attributes a{sv}, state a{sv}, relevance d, stale_ms x) ->
id`, `Update(id, state a{sv}, alert b, stale_ms x)`, `End(id, final_state a{sv}, dismiss_ms x)`
(`0` = default, `-1` = immediately); signals `ActionInvoked(id, key)`, `Dismissed(id)`. Payload of
`attributes + state` at most 4 KB (reject larger with an error). At most 5 active activities per
app (est.).

Lifetime: an activity can stay active at most 8 h after start; then it is ended automatically.
An ended activity stays on the lock screen until `dismissAt` or at most 4 h after ending, and never
more than 12 h after start in total. A user swipe dismisses it immediately (emits `Dismissed`).

Built-in producers: none required for the store itself; the Clock app (timers), phone (ongoing
call) and media (see 3.6, kept as its own platter) are the first clients (app tasks, out of scope
here except the mock data).

### 13.2 Lock screen / cover sheet presentation

| Part | Spec |
|---|---|
| Width | `platterWidth` (371) |
| Height | 84..160 pt; content decides within the range; above 160 the content is clipped (est.) |
| Padding | 14 pt all sides (aligns with notification content) |
| Radius | 22 pt; inner rounded elements concentric (inner radius = 22 - inset) |
| Background | default: material `regular` (light in light mode, dark in dark mode); or the activity's `background` colour (must keep 4.5:1 contrast with its text, otherwise fall back to the material) |
| Position | top of the content list, above now playing and notifications, ordered by relevance then start |
| Text | medium weight or heavier for key values; small text sparingly |
| Stale | a 13 pt "Not updated" (est.) secondary line or dims the value to 60 % |
| Updates | changed values crossfade (numbers count with a vertical roll), height changes animate (0.40, 0.90); no update animation lasts more than 2 s |
| Tap | open the app (pending launch when locked) |
| Swipe left | reveals a single "Clear" (dismiss) button, full swipe dismisses |

Templates (all inside the 14 pt padding):

1. **progress**: leading glyph 32 pt + title (17 pt SemiBold) + subtitle (15 pt secondary) on the
   left; trailing primary value (28 pt SemiBold tabular, e.g. "8 min") right-aligned; below, a
   6 pt progress bar full inner width (track white/black 15 %, fill = accent) with optional end
   labels. Height 100 (est.).
2. **timer**: left two round buttons 44 pt (pause/resume, cancel; fill white 20 %, glyph 20 pt) or
   the glyph; right: label (15 pt) over a large countdown (34-40 pt SemiBold tabular) counting
   locally from `endTime` (no per-second updates over D-Bus). Height 84.
3. **score**: two sides (icon 32 pt + short name 13 pt + value 34 pt SemiBold) with a centre status
   (13 pt, e.g. "2nd half 63'"). Height 100.
4. **call**: avatar/glyph 40 pt, name 17 pt SemiBold, duration counting up (15 pt tabular), mute and
   end buttons (44 pt; end in `Theme.red`). Height 84.
5. **generic**: title + up to 2 lines + optional trailing value, like a notification but without
   the app icon tile (a small 20 pt glyph instead). Height 84.

### 13.3 Alert updates

`Update(..., alert = true)`:

- Locked, screen off: wake the screen (`ShellState.requestWake("activity")`), play the
  notification haptic/sound, the activity platter bumps (1.0 -> 1.03 -> 1.0) and moves to the top
  of the list for this wake.
- Unlocked, cover sheet closed: the lock presentation is shown as a **banner** (section 10 frame,
  height of the activity, dwell 5 s; tap opens the app; swipe up dismisses the banner only).
- No more than 1 alert per activity per 60 s (est.); excess alerts update silently.

### 13.4 Compact presentation around the cutout (P2)

While unlocked and an activity is active, the status bar draws a black capsule around the
waterdrop cutout: height 32 pt (est.), the cutout centred, leading and trailing compact views of
up to 52 x 32 pt each (glyph or short value, e.g. timer "4:12"), capsule radius 16. Two or more
activities: the most relevant gets the capsule, a second one a 32 pt detached circle (minimal
view) to its right. Tap: open the app; long press: show the lock presentation as a banner. The
status bar's own items move aside to make room (statusbar module task SB-2).

### 13.5 Mock data

`TESSERA_MOCK=1` seeds one `timer` activity ("Pasta", 7:30 remaining, frozen with fake time) only
when `TESSERA_MOCK_LIVE=1` (est.), so existing screenshots stay unchanged.

---

## 14. Haptics

| Event | Haptic |
|---|---|
| Notification arrives (not silent, allowed to alert) | `notification(Success)` (existing) |
| Critical notification arrives | `notification(Warning)` (est.) |
| Banner swiped away | `impact(Light)` |
| Banner / card long look opens | `impact(Medium)` |
| Stack expands / collapses | `selection()` |
| Row swipe settles open | `selection()` |
| Row crosses full-swipe threshold | `impact(Light)`; crossing back `selection()` |
| Clear capsule second tap (group/history) | `impact(Light)` |
| Passcode key | `selection()` only if keyboard feedback is on |
| Wrong passcode | `notification(Error)` |
| Correct passcode | `notification(Success)` (Tessera choice, optional) |
| Quick control fires | `impact(Heavy)` |
| Cover sheet commits short of full | `impact(Light)` |
| Live activity alert while locked | `notification(Success)` |

---

## 15. Accessibility

- Every interactive element has `Accessible.role`/`Accessible.name`: clock ("10:30, Monday 1
  June"), each notification ("Messages, Alex, See you at 8?, now"), stacks ("Messages, 3
  notifications, collapsed"), quick controls ("Flashlight, off. Hold to turn on"), passcode keys
  ("2, ABC"), dots ("3 of 6 digits entered").
- Alternatives for gestures (exposed as accessible actions): stack expand/collapse, "Options",
  "Clear", "Open", "Show more" (long look), unlock ("Unlock"), cover sheet "Close".
- Text size: cards, headers, pills follow `Theme.textScale`; a card never truncates its title to
  less than 1 line; body max lines grow to 6 at the two largest sizes (est.).
- Bold text: `Theme.boldText` already maps Regular -> DemiBold.
- Reduce Motion: see 2.3. Reduce Transparency (new `LiveSettings.reduceTransparency`, P2): all
  materials use their opaque `fallback` colours; the long-look backdrop becomes black 60 %.
- Contrast: white-on-wallpaper text relies on the scrims; never place lock content in the
  free area without the scrim.
- Touch targets at least 44 x 44 pt (pills and the 28 pt clear circle get 8 pt hit margins).

---

## 16. Appearance

### 16.1 Light / dark

- Lock content (clock, date, accessories, pad, controls) is always white on the wallpaper.
- Dark mode dims the lock wallpaper with black 12 % (existing) and the scrims are stronger.
- Platters: light mode = light `regular` material, black label text, secondary grey; dark mode =
  dark material, white text. Peek layers use the same material.
- Banners follow the same rule. The cover sheet uses the same materials as the lock screen (today
  Tessera uses a separate "dark" white-tile style on a blurred veil: retire it with 11).

### 16.2 Materials (software renderer)

Tests run with the software renderer: Materials show their fallback tint; long-look blur falls
back to the dimmer. Code gated on `Material.effectsAvailable` must be correct both ways.

### 16.3 Live activity colours

Custom backgrounds only on the lock presentation; the compact capsule is always black with
coloured glyphs (accent) and white text.

### 16.4 Always-on (P2, note only)

If an always-on mode is added: wallpaper dimmed to ~20 % brightness, platters lose material and
become outlines, no animations except the minute change, live activity values update at most once
a minute.

---

## 17. Edge cases

1. Notification arrives while the finger is on the unlock zone: the list updates without moving
   the layer; the gesture continues.
2. Notification arrives while the pad is shown: list updates underneath (invisible), haptic
   plays, no banner.
3. Notification closed by its app while shown in a banner / long look / swipe-open row: banner
   exits, long look closes, row slides out.
4. Notification replaced (`replaces_id`) while its row is swiped open: content updates, the row
   stays open (existing rule).
5. 200-entry cap: oldest history entries are closed first (reason 4), never recent ones while the
   lock screen shows them (est.).
6. Clock change across midnight / time zone: timestamps and the date re-render once (`Clock`).
7. Very long title/app name: title 1 line with ellipsis; header app name 1 line.
8. Picture fails to load: no reserve space, text uses the full width.
9. Unknown app icon: letter tile (existing).
10. Pending launch app was uninstalled: unlock completes, nothing launches, no error dialog.
11. Passcode lockout ends while the screen is off: next wake shows the normal pad.
12. Screen off during the unlock flight: the flight completes (unlocked), then power blanks; next
    power key press locks normally.
13. Cover sheet pulled while a banner is visible: banner drops (existing).
14. Mid-drag interruption (incoming call overlay, power menu): gestures cancel and spring back.
15. Live activity ends while its banner is shown: banner updates to the final state, then leaves.
16. Live activity with `relevance` ties: earlier start first.
17. Rotation: lock screen and cover sheet stay portrait; banners follow the app orientation (P2).
18. Mock mode: everything renders with no D-Bus (existing rule).

---

## 18. Current Tessera vs spec

Observed with the prebuilt `tessera-shot` (xvfb, GL, mock, fake time 2026-06-01 10:30), screenshots
under `/tmp/spec-lockscreen/` (not committed).

### 18.1 What exists and is right in spirit

- Lock layer follows the finger 1:1, rubber-bands downward, flick projection decides, spring
  inherits velocity; `lockProgress` drives the wallpaper zoom; `locked` flips after the flight.
- Passcode: six dots, round keys with letters, touch-down entry, shake + error haptic + clear,
  escalating lockout persisted with boot-time clocks, PAM/mock/record backends, drag-down to
  dismiss the pad, screen-off closes the pad.
- Flashlight/camera hold-to-activate with growing circle and heavy haptic.
- Now playing platter (art, title, artist, play/pause).
- fdo notification server with persistence, DND, per-app prefs, previews toggle, replace-in-place,
  pictures, transient, critical never expires.
- Banners: spring entry, 1:1 tracking, swipe-up dismiss, pull-down expand with actions, dwell
  rules, replacement, foreground suppression (all pass in isolated QML tests).
- Lists grouped by app with stacked peeks, tap to expand, Show Less / Clear All, swipe-left Mute /
  Clear, long press expanded card with actions, Clear All in the center.
- Notification Center pulls from the top-left with 1:1 tracking and closes from the bottom edge.

### 18.2 Broken when run (observed vs expected)

| # | Where | Observed | Expected |
|---|---|---|---|
| B1 | `modules/notifications` `NotificationActions.open` + `modules/lockscreen` | Tap on a lock-screen notification does nothing: `tessera-shot --state '{"locked":true}' --script '[{"tap":[196,690]},{"wait":800},{"expect":{"locked":false}}]'` exits 6 (`locked` stays true), no pad, no launch. `ShellState.pendingLaunchAppId` (added by core) is unused by both modules. | Tap requests unlock (pad when a passcode is set) and opens the app afterwards (4.6, 7.1). |
| B2 | `modules/notifications/qml/NotificationBanners.qml` (banner `DragHandler`) in the full shell | Dragging a banner up (196,90 -> 196,10) leaves it in place; pulling it down (196,90 -> 196,180) opens the home-screen Search behind the banner and the banner does not expand. Tap works. The isolated QML tests pass because no home screen sits underneath. | Banner owns the drag once it started on it (10.4): swipe up dismisses, pull down opens the long look. Grab must not be taken over by home-screen handlers. |
| B3 | `modules/notifications/qml/NotificationRow.qml` in the cover sheet | Horizontal swipe on a card in the open Notification Center (300,250 -> 200,250, touch or mouse) does not move the card; the home-screen page behind the sheet moves instead. Mute/Clear never appear. | Card follows the finger, reveals actions, full swipe clears (7.2, 7.3); nothing below the sheet reacts. |
| B4 | `modules/lockscreen/qml/LockScreen.qml` (`unlockGesture`, a full-height `EdgeSwipeArea` with `CanTakeOverFromAnything` and no axis lock) | Horizontal swipe on a lock-screen notification (300,690 -> 200,690) does nothing: the unlock area claims the drag, then releases with ~0 vertical distance. Row swipe is unusable on the lock screen. | Horizontal drags on cards belong to the row (axis lock 2.4); unlock only from the 80 pt zone (4.1). |
| B5 | `modules/lockscreen` charging | With `--set '{"Battery":{"charging":true}}'` the lock screen shows no charging indication (only the status-bar battery turns green), although the README lists `lock-charging.png` as an acceptance screen. | Charging line replaces the date for 4 s on connect / on tap (3.2). |

### 18.3 Wrong or missing vs spec

| Area | Current | Spec |
|---|---|---|
| Clock | 96 pt DemiBold, date 20 pt at 72 % white | 108 pt (est.), layout grid 3.1 |
| Status bar while locked | shows "10:30" left, duplicating the big clock | carrier/network on the left while locked/cover |
| Accessories | none | inline + 4-slot row (3.3) |
| DND pill | none on the lock screen | 3.4 |
| Unlock zone | anywhere on the screen | bottom 80 pt; middle drags reveal history (4.1, 11.3) |
| Tap on empty lock area | nothing | indicator bounce + hint (4.5) |
| Passcode pad | darkened (not blurred) wallpaper; keypad vertically centred, title just above it; "Cancel/Delete" directly under the keypad; no Emergency | blurred wallpaper, title at 118, keys 78 pt, bottom row Emergency / Cancel at y 790 (4.3) |
| Recent vs history | everything in one list forever | seen flag, history section, "No Older Notifications" (3.7, 11.3) |
| Display modes | list only | count / stack / list (3.7) |
| Platter metrics | 361 wide (16 pt margins), 12 pt gaps, 2 body lines in banners, picture 44 pt | 371 wide, 8 pt gaps, 4 lines, 38 pt thumbnail (5.1) |
| Swipe actions | solid orange "Mute" / red "Clear" | material "Options" (menu with timed mute) / "Clear"; swipe right opens (7.2-7.6) |
| Group header | uppercase caption app name, "Show Less" + "Clear All" pills | 20 pt app name, "Show less" + clear circle with two-step confirm (6.4) |
| Long look | dim only, card grows in place, actions as rows inside the card | blurred backdrop, header with close, separate action menu platter (8) |
| Banner | 2 body lines; no overshoot; same-group arrival leaves and re-enters | 4 lines, overshoot entry, in-place bump; persistent style (10) |
| Notification Center | separate blurred-home sheet with "Notifications" title, "Clear All", white-tile "dark" cards | the lock screen as a cover sheet; history header with clear circle (11) |
| Now playing | 72 pt row: art, titles, play/pause | scrubber, previous/next, output button (3.6) |
| Live activities | none | store + D-Bus + templates + alert banners + compact capsule (13) |
| Previews | bool (on/off everywhere) | always / when unlocked / never (5.2) |
| Interruption levels | low/normal/critical only | passive/active/time-sensitive/critical (12.1) |
| Timed mute | permanent mute only | 1 h / today (7.6) |
| Summary | none | P2 (12.3) |
| Side swipes | none | camera left (P2), today right (P2) (4.7) |
| Accessibility | no `Accessible` names on lock items | 15 |

---

## 19. Implementation tasks

Ownership follows AGENTS.md: one module per task. Items that need core/shell changes are tasks for
`modules/core` (to be filed as core requests by the module owners and done by the architect).
Sizes: S <= 0.5 day, M 1-2 days, L 3+ days.

### P0 (broken or core to the feel)

**CORE-1 (modules/core, S): EdgeSwipeArea axis lock.** Add `axisLock: bool` (default true for
vertical edges) so a vertical edge gesture does not activate (or gives up its grab) when the first
6 pt of motion is outside the 1.2 cone (2.4). Acceptance: new `tst_edgeswipearea` cases: a
horizontal drag inside a BottomEdge area with `thickness = height` leaves `active` false and a
child horizontal DragHandler receives the drag; existing lockscreen/notifications/appswitcher
tests stay green.

**NO-1 (modules/notifications, S): Banner drags win over the home screen (B2).** Banner
`DragHandler`: `grabPermissions: PointerHandler.CanTakeOverFromAnything` (or take-over forbidden),
y-axis only, and a press-claiming handler so the home Search pull never starts under a banner.
Acceptance: shell-level shot script
`[{js: notify Mail}, {wait:1000}, {drag:{from:[196,90],to:[196,10],ms:200}}, {wait:700},
{expectSingleton:{"Tessera.Notifications/NotificationStore":{"count":3}}}, {shot: banner gone}]`
(the notification stays listed, the shot shows no banner) plus a QML test in
`tst_notifications.qml` that instantiates a sibling DragHandler (`CanTakeOverFromAnything`,
yAxis) under the banner and asserts the banner leaves and the sibling never activates; a pull-down
test asserting `expanded` and `ShellState.searchOpen === false`. Screenshot `banner-pulled.png`
regenerated.

**NO-2 (modules/notifications, S): Row swipe wins in the cover sheet (B3).** Row `DragHandler`
x-axis with grab permissions that refuse take-over by underlying handlers; the sheet's input
shield must block a horizontal home pager. Acceptance: shot
`--state '{"ncOpen":true}' --script '[{"wait":500},{"drag":{"from":[300,250],"to":[200,250],"ms":400,"release":false}},{"shot":"/tmp/x.png"}]'`
shows the card offset and the Options/Clear buttons; QML test with a horizontal sibling handler
underneath asserting `row.offset < -50` and the sibling inactive.

**NO-3 (modules/notifications, S): Lock-screen tap requests unlock-and-open (B1, part 1).**
`NotificationActions.open` while locked: write `ShellState.launchOrigin`,
`ShellState.pendingLaunchAppId = appId`, remember the id to `activate` after unlock, and emit a
store signal `unlockRequested()` (or call the Registry `lockscreen` object). Add
`pendingLaunchAppId` to the README `Writes:` line. Acceptance: QML test: locked, tap a row ->
`ShellState.pendingLaunchAppId === appId`, notification still listed.

**LS-1 (modules/lockscreen, M): Consume pending launch; unlock zone; axis lock (B1 part 2, B4).**
Lock screen listens for the unlock request (4.6 step 2), launches `pendingLaunchAppId` after
success and clears it (also on cancel); `Writes:` gains `pendingLaunchAppId`. Restrict the unlock
gesture to the 80 pt zone + upward drags on empty wallpaper (until history lands, keep empty
wallpaper unlocking), using CORE-1 axis lock (until then a local guard: ignore the gesture when
`|lateral| > |distance|` at start and do not take the grab). Acceptance: tests
`test_tapNotificationUnlocksAndLaunches` (no passcode: `locked` false, `foregroundAppId` = app),
`test_tapNotificationWithPasscodeShowsPadThenLaunches`, `test_cancelClearsPendingLaunch`,
`test_horizontalSwipeOnCardDoesNotUnlock` (row offset < 0, `lockProgress` 0); shot expect
`[{"tap":[196,690]},{"wait":1200},{"expect":{"locked":false,"foregroundAppId":"org.tessera.mock.messages"}}]`
(adjust the coordinate to the Alex card); screenshot `lock-swipe-row.png`.

**LS-2 (modules/lockscreen, S): Charging indication (B5).** 3.2 charging line for 4 s on connect
and on tap of the clock while charging. Acceptance: test toggling `Battery.charging` shows
`lockCharging` item with text containing "82" and hides it after 4 s (fake timer); screenshot
`lock-charging.png` regenerated.

### P1

**CORE-2 (modules/core, S): `ShellState.ncShown` (real 0..1, writer notifications)** for the
cover-sheet position (11.1); also `LiveSettings.notificationPreviewsMode` (always/whenUnlocked/
never), `notifications.lockDisplay`, `notifications.apps[].bannerStyle`, `lockscreen.accessories`
keys in docs/SETTINGS-KEYS.md. Acceptance: `tst_corerequests` covers defaults and reset.

**NO-4 (modules/notifications, M): Store: seen/history, timed mute, previews mode, levels.**
Roles `seen`, `history`; `markAllSeen()`; `lockModel` = recent groups, new `historyModel`;
`setMuted(appId, untilMs)` with expiry; previews tri-state with locked-aware `shownBody`;
interruption mapping 12.1 (`x-tessera-interruption` hint); critical arrival haptic. Acceptance:
C++ tests in `tst_notifications_dbus.cpp` for hint parsing and mute expiry (fake clock); QML tests
`test_unlockMovesRecentToHistory`, `test_mutedForAnHourHasNoBanner`,
`test_previewsWhenUnlockedHidesBodyWhileLocked`.

**NO-5 (modules/notifications, M): Platter, stack and header restyle.** Metrics of 5.1, 6.2, 6.4
(371 width, 8 pt gaps, 4 body lines, 38 pt thumbnail, pressed scale, header with 20 pt app name,
"Show less", two-step clear circle); retire the "dark" white-tile style for the material.
Acceptance: tests for two-step clear (`clearGroup` called only on the second tap within 3 s),
body `lineCount <= 4` collapsed; screenshots `lock-notifications.png`, `nc.png`, `nc-dark.png`,
`group-expanded.png`.

**NO-6 (modules/notifications, M): Swipe actions: Options / Clear / swipe-right open.** 7.2-7.6
with the options menu (timed mutes, turn off, settings). Acceptance: tests
`test_fullSwipeStretchesClearAndHaptics` (Haptics records `impact`), `test_optionsMuteForAnHour`,
`test_swipeRightOpens`; screenshot `row-options.png`, `row-menu.png`.

**NO-7 (modules/notifications, M): Long look.** Section 8: blurred backdrop (GL) / dimmer
(software), header with close, separate action menu platter, 500 ms press with press-in scale,
swipe up to dismiss, opened from banner pull-down too. Acceptance: tests for open timing (no open
at 300 ms, open at 550 ms), action menu row count = actions (max 4), swipe-up closes; screenshots
`long-look.png`, `long-look-dark.png`.

**NO-8 (modules/notifications, M): Banner motion and styles.** Overshoot entry, in-place
same-group bump, 4 lines, persistent style, 80 ms overlap replacement, long look on pull.
Acceptance: tests `test_sameGroupUpdatesInPlace` (no `slide` exit), `test_persistentBannerStays`
(advance > 15 s); screenshots `banner.png`, `banner-dark.png`.

**NO-9 (modules/notifications, M): Cover-sheet gesture hand-off.** NotificationCenter keeps the
gestures, writes `ncShown` (CORE-2), stops drawing its own sheet once LS-4 lands (behind a
property `drawsSheet`, default true until then); history header and clear circle live in the
shared list component. Acceptance: existing center tests green; new
`test_ncShownFollowsFingerAndSettles`.

**LS-3 (modules/lockscreen, M): Passcode pad layout and blur.** 4.3/4.4: blurred lock wallpaper,
title/dots/message positions, 78 pt keys with 24/16 gaps, bottom row Emergency (hidden without
telephony) / Cancel-Delete, "Phone Unavailable" lockout title, optional key haptic. Keep all
`objectName`s. Acceptance: existing passcode tests green; new `test_cancelSitsInBottomRow` (y >
750), `test_lockoutTitle`; screenshots `lock-passcode.png`, `lock-passcode-light.png`,
`lock-passcode-dark.png`.

**LS-4 (modules/lockscreen, L): Layout grid, recent/history list, display modes, cover sheet.**
3.1-3.4, 3.7, 4.5 hint, 11.1-11.4: clock 108 pt and grid, DND pill, bottom-anchored list with
top fade mask, history reveal by upward drag on the list / middle area, count/stack/list modes
(setting + pinch P2), `markAllSeen()` on unlock, cover-sheet rendering when unlocked and
`ncShown > 0` (no auth, bottom swipe closes through NotificationCenter). Acceptance: tests
`test_middleDragRevealsHistoryNotUnlock`, `test_stackModeShowsOnePile`, `test_countModeTapLists`,
`test_coverSheetFollowsNcShown`, `test_tapEmptyShowsHint`; shot expect
`--state '{"ncOpen":true}'` shows `lockClock` visible and `locked:false`; screenshots `lock.png`,
`lock-dark.png`, `lock-stack.png`, `lock-history.png`, `nc.png` (cover sheet).

**LS-5 (modules/lockscreen, M): Now playing platter.** 3.6: scrubber, elapsed/remaining,
previous/next, output button placeholder, compact variant. Acceptance: tests for transport calls
on the mock `Media` and scrubber seek; screenshot `lock-media.png`.

**LS-6 (modules/lockscreen, S): Host live activities.** Show `LiveActivityView`s (NO-10) at the
top of the list, tap = pending launch, swipe-left dismiss. Acceptance: test with mock activity:
item `liveActivity` above `lockMedia`; screenshot `lock-live-activity.png`.

**SV-1 (modules/services, L): LiveActivityStore + D-Bus.** 13.1 model, limits (4 KB, 8 h, 4 h,
12 h, 5 per app), stale timer, `Start/Update/End`, signals, mock seed behind
`TESSERA_MOCK_LIVE=1`, `requestWake("activity")` on alert while locked. Acceptance: C++ test on a
private bus (start/update/end round trip, size rejection, auto-end at 8 h with fake clock).

**NO-10 (modules/notifications, L): LiveActivityView templates + alert banners.** 13.2 templates
(progress, timer with local countdown, score, call, generic), stale styling, update transitions,
alert banner path 13.3 with rate limit. Acceptance: QML tests per template (sizes within
84..160), `test_alertUpdateShowsBannerWhenUnlocked`; screenshots `la-progress.png`, `la-timer.png`,
`la-timer-dark.png`, `la-banner.png`.

**SB-1 (modules/statusbar, S): Carrier instead of time while locked / cover sheet.** Acceptance:
test `locked: true` -> time label hidden, carrier label visible; screenshot via the lock screen.

### P2

**LS-7 (modules/lockscreen, M): Accessories host.** Inline + 4-slot row (3.3), DEPENDS
`Tessera.Widgets` (allowed by the DAG), configuration from `lockscreen.accessories`, tap =
pending launch. Acceptance: test with 1 rectangular + 2 circular fits in 336 pt; screenshot
`lock-accessories.png`.

**WG-1 (modules/widgets, M): Accessory widget family.** Circular (battery ring, next alarm),
rectangular (next event), inline (weather, date add-on); monochrome vibrant rendering; sizes
72/160x72/234x26. Acceptance: component tests per accessory; screenshot
`accessories.png`.

**LS-8 (modules/lockscreen, M): Side swipes.** Left = camera (interim unlock-then-launch), right =
today widgets column. Acceptance: tests that a left swipe on empty area past half width launches
the camera after unlock and that a swipe on a card does not.

**SB-2 (modules/statusbar, M): Compact live activity capsule around the waterdrop.** 13.4.
Needs DEPENDS `Tessera.Services` only (store lives there). Acceptance: test the capsule width
= 49 + leading + trailing and that tap launches the app; screenshot `statusbar-live.png`.

**NO-11 (modules/notifications, L): Scheduled summary.** 12.3. Acceptance: fake-time test that
held notifications produce one summary at 08:00.

**NO-12 (modules/notifications, M): Inline reply action.** fdo `inline-reply` capability, field
in the long look, `NotificationReplied` signal. Acceptance: D-Bus round trip test.

**LS-9 (modules/lockscreen, S): Accessibility pass.** Accessible roles/names/actions (15),
Reduce Motion variants (2.3). Acceptance: test reading `Accessible.name` of clock, keys, buttons;
reduce-motion test asserting no shake overshoot.

**ST-1 (apps/settings, M): Notification settings pages.** Show previews tri-state, lock display
mode, per-app banner style, timed mute view, summary schedule, lock-screen accessories picker.
Acceptance: app tests writing the keys; screenshots in the app's screens folder.

**SV-2 (modules/services, L): Biometric unlock facade (fprintd).** FP4 side fingerprint sensor:
`Biometrics.available`, `verify()` signal; lock screen then shows the open padlock and skips the
pad. Acceptance: mock backend test; lockscreen follow-up task.

**HS-1 (modules/homescreen, S): Icon zoom-in on unlock.** Rows scale 1.15 -> 1.0 with 40 ms
stagger, driven by `lockProgress`. Acceptance: test icons' scale at `lockProgress` 0.5.
