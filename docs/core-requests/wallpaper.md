# Core requests from wallpaper

1. **Packaging / runtime dependency**: the module now links Qt6::Sensors
   (accelerometer parallax) and builds shaders with Qt6::ShaderTools
   (build-time only). The postmarketOS package needs `qt6-qtsensors` (and its
   iio-sensor-proxy plugin, `qt6-qtsensors` ships it) at runtime. Without a
   sensor the wallpaper simply stays still (`Parallax.available` is false).
2. **Settings app**: a future Settings module should bind its wallpaper grid to
   `WallpaperStore.model` (roles `id name style light dark isHome isLock`),
   render cells with `WallpaperThumbnail`, and call
   `WallpaperStore.setHome/setLock/setBoth`. Nothing is needed from core.
3. **Screen-off**: parallax stops while the wallpaper is hidden (app in front,
   lock screen not shown). When the display is off but nothing is hidden the
   sensor keeps running (20 Hz, dropping to 5 Hz after 4 s of stillness); if core exposes a `ShellState.screenOn` (or
   similar), the wallpaper will release the sensor on it.

## Core status (core/requests wave)

- Packaging dependency: packaging owner.
- Settings app: informational.
- Screen-off: `ShellState.screenOn` already exists (writer: power); the wallpaper can bind to it today. No core change needed.
