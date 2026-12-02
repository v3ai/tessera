// SPDX-License-Identifier: GPL-3.0-or-later
// What happens to a camera frame before the networks or the preview see it (docs/specs/biometrics.md
// 6.1, 6.2): turn it upright as libcamera describes the sensor mounting, and lift a dark frame.
// Shared by tessera-faced (camera, engine worker, --self-test) and the host tests; Qt Gui only.
#pragma once

#include <QImage>
#include <QString>
#include <QTransform>

namespace FramePrep {

// How a camera's frames sit, in libcamera's terms: `rotation` is the counter-clockwise turn (0, 90,
// 180, 270) that shows the image upright, applied after a horizontal flip when `mirrored`. That is
// the meaning of properties::Rotation and of CameraConfiguration::orientation (an EXIF orientation:
// Orientation::Rotate90 is EXIF 8, "turn 90 degrees counter-clockwise to view").
// The Fairphone 4 front sensor reports Rotation 90: its frames need a quarter turn counter-clockwise.
struct Orientation {
    int rotation = 0;
    bool mirrored = false;
    bool operator==(const Orientation &o) const { return rotation == o.rotation && mirrored == o.mirrored; }
};

// properties::Rotation (any multiple of 90; other values count as 0).
Orientation fromRotation(int degrees);
// libcamera::Orientation, whose values are the EXIF orientation tag 1..8 (anything else: upright).
Orientation fromExif(int exif);
// The clockwise angle Qt needs (QTransform::rotate turns clockwise on screen, y down).
int clockwiseDegrees(const Orientation &o);
// Maps frame pixels to upright ones (flip first, then the turn).
QTransform uprightTransform(const Orientation &o);
// "rotate 90 ccw", "mirror + rotate 180 ccw", "upright": for the logs.
QString describe(const Orientation &o);

// The upright RGB888 frame the engine works on; metadata (QImage::text) is kept.
QImage upright(const QImage &frame, const Orientation &o);

// Mean luma (BT.601, full range) of an RGB888 frame and its 1st / 99th percentiles.
struct LumaStats {
    double mean = 0;
    int low = 0;
    int high = 255;
};
LumaStats lumaStats(const QImage &rgb888);

// A frame darker than kTargetLuma is stretched (black / white point from the luma percentiles, gain
// at most kMaxGain) and then lifted by a gamma so its mean lands near the target. The camera's own
// exposure stays the first fix; this only keeps the preview visible and gives the detector a face it
// can find while the softisp AGC is still converging or has run out of exposure.
constexpr double kTargetLuma = 110;
constexpr double kBrightEnough = 90;  // frames at or above this mean are left alone
constexpr double kMaxGain = 4.0;
constexpr double kMinGamma = 0.45;
struct Normalised {
    bool applied = false;
    double before = 0;
    double after = 0;
};
Normalised normalise(QImage &rgb888);

// The luma the scan and enrolment logic judge ("tooDark", guidance "dark", 6.2 / 6.8): the lifted
// frame's, unless the camera delivered next to nothing (raw mean below kTooDarkRaw, est.): lifting
// that only shows sensor noise, and more light is the honest answer.
constexpr double kTooDarkRaw = 15;
double judgedLuma(const Normalised &n);

// The enrolment preview: centre square of the upright frame, `side` px, mirrored like a mirror.
QImage previewImage(const QImage &upright, int side = 240);

} // namespace FramePrep
