// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QtGlobal>

// A log file the user can send along when the camera does not work: every "tessera.camera" line
// (devices, pipelines, bus errors) goes to ~/.local/state/tessera/camera.log as well as to the
// normal log. libcamera's and GStreamer's own messages go to camera-libcamera.log / camera-gst.log
// beside it (their environment variables, set before either library is loaded).
//
// Nothing is written until enable() is called, and the app calls it only for a real camera:
// never in mock mode and never in tests. TESSERA_CAMERA_LOG_FILE=<path> moves the file,
// TESSERA_CAMERA_LOG_FILE=0 turns the whole thing off.
namespace cameralog {

// Where the log goes: TESSERA_CAMERA_LOG_FILE, else $XDG_STATE_HOME/tessera/camera.log, else
// ~/.local/state/tessera/camera.log. Empty when disabled.
QString defaultPath();
// Starts logging to `path` (defaultPath() when empty). Once only; returns whether a file is in use.
bool enable(const QString &path = QString());
// The file in use, "" when logging to a file is not active.
QString path();
// Same, with the home directory written as "~", for the screen.
QString displayPath();

// Milliseconds since this process started (from /proc, else since the first call).
qint64 sinceStartMs();
// Logs one "phase <name> +<ms> ms since start[ <detail>]" line in the "tessera.camera" category and
// returns it. The phase lines in camera.log say where the time to the first picture goes.
QString phase(const QString &name, const QString &detail = QString());

} // namespace cameralog
