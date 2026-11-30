# Core request: services-connectivity

Owner: `services-connectivity` (Network and Bluetooth facades).
The facades are complete and tested on mocks; these items need something
outside `modules/services/**`.

## 1. Packaging / CI dependencies (cmake, packaging)

The real backends use `KF6NetworkManagerQt` and `KF6BluezQt`. Both are found
with `find_package(... QUIET)` in `modules/services/CMakeLists.txt`; without
them the build still succeeds and `Network`/`Bluetooth` report
`available: false`. Please add to the postmarketOS APKBUILD `makedepends` and
the CI image: `networkmanager-qt-dev` (KF6) and `bluez-qt-dev` (KF6), and to
`depends`: `networkmanager`, `bluez`, `modemmanager`.

## 2. Permissions (device image)

- NetworkManager: the session user must be allowed to toggle radios, add and
  remove system connections and activate them (polkit actions
  `org.freedesktop.NetworkManager.enable-disable-wifi`,
  `...settings.modify.system`, `...network-control`). On postmarketOS the
  `networkmanager` group (or a polkit rule for the shell user) covers this.
- BlueZ: the user must be in the `bluetooth` group / have the D-Bus policy to
  register an agent (`org.bluez.AgentManager1`). The shell registers
  `/org/tessera/bluez/agent` with capability DisplayYesNo.
- rfkill: Bluetooth power uses `Manager::setBluetoothBlocked(false)` before
  `Powered=true`; needs `/dev/rfkill` write access (same group on pmOS).

## 3. Control Center and Settings wiring (controlcenter / settings owners)

- Connectivity tile: `Network.airplaneMode`, `Network.wifiEnabled`,
  `Network.cellularEnabled`, `Bluetooth.enabled`, `Network.hotspotEnabled`
  are writable switches; long press panels can bind a ListView to
  `Network.accessPointModel` / `Bluetooth.deviceModel`.
- Wi-Fi picker: call `Network.scan()` when the list opens, show a spinner while
  `Network.scanning`, `Network.connectToNetwork(ssid, password, cb)` for the
  join (empty password for known/open networks), `Network.lastError` for the
  failure text, `Network.forget(ssid)` for "Forget this network".
- Bluetooth picker: `Bluetooth.startDiscovery()` while visible and
  `stopDiscovery()` when closed; bind a confirmation sheet to
  `Bluetooth.pairingAddress !== ""` showing `pairingName` and `pairingPasskey`
  and answer with `confirmPairing(true|false)`.

## 4. Persistence (done locally; optional follow-up)

Airplane mode and the radios' previous state are persisted by the facade in
`<Session::configDir()>/connectivity.conf` (mode 0600) and re-applied at startup
(mock/ephemeral sessions skip it). The hotspot PSK is cached in
`hotspot.conf` next to it (0600) and recovered from the NM profile's secrets when
the cache is missing. If core later offers a shared key/value store, these two
files could move into it; no action needed now.

## 5. Real-device smoke test (before merge)

The NM and BlueZ backends have only been compile-checked and unit-tested on their pure
logic (`classifyActivation`). Please run on a Fairphone 4: join WPA2 with a wrong then a
right password, toggle the hotspot, pair a phone and a headset, restart the shell in
airplane mode.

## Core status (core/requests wave)

- Packaging / permissions / real-device smoke test: **deferred** (packaging owner and hardware).
- Control Center and Settings wiring: informational.
- Persistence: **now available.** `SettingsStore` (`~/.config/tessera/settings.json`) can replace `connectivity.conf` / `hotspot.conf` if the services owner wants; no action needed.
