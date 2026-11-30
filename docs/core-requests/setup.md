# Core requests: setup

## Shared passcode store for the lock screen
- Status: open (BLOCKING: the setup assistant hides its Passcode step until this lands; then set `SetupAssistant.passcodeStepEnabled: true`)
- Need: one place that owns the device passcode, used by setup (writer) and
  the lock screen (verifier). Neither module may depend on the other
  (siblings in the middle row of the module DAG), so it has to live in
  `modules/services` or core.
- Why: the first-run assistant lets the user create a 6 digit passcode; the
  lock screen must ask for exactly that code. Today the lock screen README
  talks about PAM and a mock code (1234); nothing is shared.
- Proposed API: a `Passcode` singleton in Tessera.Services:
  `bool isSet`, `Q_INVOKABLE bool set(QString code)`, `bool verify(QString code)`,
  `void clear()`, `int length` (6), `int failedAttempts`, `QDateTime lockedUntil`
  (back-off). Storage format = what setup already writes to
  `~/.config/tessera/settings.json`, key `"passcode"`:
  `{"algo":"pbkdf2-sha256","iterations":100000,"salt":"<hex>","hash":"<hex>","length":6}`
  (hash = PBKDF2-HMAC-SHA256(code, salt, 32 bytes); legacy `sha256-iter` still verifies; see `modules/setup/src/setupstore.cpp`,
  `derive()`); the file is mode 0600 and other keys in it are preserved.
  The services owner can move `SetupStore::setPasscode/verifyPasscode/verifyAt`
  as is.
- Update (lock screen as merged): the lock screen does NOT read `settings.json`. `LockAuth`
  verifies the typed digits through PAM service `tessera` (the account password) and is
  switched on by `[lock] passcode=true` in `lockscreen.conf`. A code created in setup is
  therefore not what the lock screen asks for, and setup cannot set the account password
  (no privilege). Setup also must not flip `[lock] passcode=true`: the user would be locked
  out behind a code PAM does not know. Needed from the lockscreen/services owners: either
  `LockAuth` verifies against the shared `"passcode"` hash (this request) and enables
  itself when it exists, or a privileged helper sets the account password from setup. Until
  then the Passcode step stays hidden (`passcodeStepEnabled: false`).
- Workaround meanwhile: `SetupStore` (module local C++ type, `QML_ELEMENT`) writes the
  file; `SetupStore::verifyAt(path, code)` is a static function the lock screen could
  call if it were allowed to link Tessera.Setup (it is not, hence this request).
  Until then the lock screen cannot enforce the passcode.

## Locale and region: who applies them
- Status: open
- Need: a `Session.locale` / `Session.region` (or a `Locale` service) that applies
  the language and region chosen in setup (`settings.json` -> `setup.language`,
  `setup.region`) to `QLocale`, translators and the clock format.
- Why: choosing "Deutsch" in the assistant should change the UI language after
  setup; today the value is stored only.
- Proposed API: `Session.locale: string` (BCP-47, e.g. `de-DE`), writable by setup,
  persisted by core; `Clock.use24h` following the region.
- Workaround meanwhile: setup stores `language`/`region` and does nothing else.

## Appearance "Auto"
- Status: open
- Need: an owner for the day/night schedule. Setup writes `ShellState.darkMode`
  once on selection and re-evaluates every minute **only while the assistant is
  visible** (dark between 19:00 and 07:00). After setup nobody follows the schedule.
- Why: "Auto" has to keep working after first run.
- Proposed API: `ShellState.appearanceMode: "light" | "dark" | "auto"` (persisted)
  and core (or a settings module) deriving `darkMode` from it with the schedule
  (later sunrise/sunset).
- Workaround meanwhile: the mode is stored in `settings.json` (`setup.appearance`).

## Wi-Fi join result
- Status: done. Network now has `connectToNetwork(ssid, pw, callback(ok, error))` and
  `connectFinished`; the Wi-Fi step uses the callback and `Network.accessPointModel`.

## Keyboard avoidance
- Status: open
- Need: nothing now. The password sheet is pinned to the top of the page so the
  on-screen keyboard (`ShellState.keyboardHeight`) cannot cover it; noted here in case
  the keyboard slot ever draws below the setup slot (z 95).
