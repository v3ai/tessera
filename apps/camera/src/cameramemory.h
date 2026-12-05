// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>

// What the Camera app remembers about each camera from one launch to the next, in its settings
// file (the same camera.conf as the user settings, group "state"):
//   - the capture attempt that worked (and how long its first frame took), and the ones that failed
//     for good, so the next start does not wait out a timeout on a rung it already knows is broken;
//   - the last exposure time, analogue gain and colour gains the auto exposure / white balance
//     settled on, so the next start begins there instead of at the sensor default (dark and tinted).
// `key` names the camera ("back", "front" + source + device).
class CameraMemory
{
public:
    // Exposure / gain / colour gains of a settled picture. exposureUs and gain are what libcamera's
    // ExposureTime / AnalogueGain controls carry; the colour gains are the red and blue multipliers.
    struct Seed {
        double exposureUs = 0;
        double gain = 0;
        double redGain = 0;
        double blueGain = 0;
        bool valid() const { return exposureUs > 0 && gain > 0 && redGain > 0 && blueGain > 0; }
        bool operator==(const Seed &o) const
        {
            return exposureUs == o.exposureUs && gain == o.gain && redGain == o.redGain && blueGain == o.blueGain;
        }
    };

    // Failures older than this are forgotten (the camera may have been busy, the update may have
    // fixed it): the rung is tried in its normal place again.
    static constexpr qint64 kFailureMaxAgeSecs = 14 * 24 * 3600;

    explicit CameraMemory(const QString &file = QString());
    // The user settings file (TESSERA_CAMERA_SETTINGS, else ~/.config/tessera/camera.conf).
    static QString defaultFile();
    QString file() const { return m_file; }

    Seed seed(const QString &key) const;
    void saveSeed(const QString &key, const Seed &seed);

    QString goodAttempt(const QString &key) const;
    int goodFirstFrameMs(const QString &key) const;
    void noteGood(const QString &key, const QString &attempt, int firstFrameMs);
    // Attempts that failed (not "busy", and another one worked in the same start) in at least
    // `minCount` starts since they last worked, within kFailureMaxAgeSecs. One failure is not
    // enough: a slow first start must not demote the full-size rung for good.
    QStringList failedAttempts(const QString &key, int minCount = 2, qint64 nowSecs = 0) const;
    void noteFailed(const QString &key, const QString &attempt, qint64 nowSecs = 0);

private:
    QString m_file;
};
