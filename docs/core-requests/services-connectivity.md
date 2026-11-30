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

## 4. Optional: persistence of airplane mode across restarts

Airplane mode is session state in the facade (the previous radio states are
kept in memory). If the shell restarts while airplane mode is on, the radios
stay off but the flag is lost. A `Session`-level key/value store (or a
documented `QSettings` organisation/application name for the shell) would let
the facade persist it; today the hotspot password uses the default `QSettings`.
