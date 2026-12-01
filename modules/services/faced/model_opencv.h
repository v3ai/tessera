// SPDX-License-Identifier: GPL-3.0-or-later
// YuNet (detector) + SFace (recogniser) through OpenCV's objdetect module (docs/specs/biometrics.md
// 2.2, 6.2). Runs on the engine's worker thread, pinned to the big cores when they exist.
#pragma once

#include "faceengine.h"

#include <QString>

#include <memory>

class OpenCvFaceModel : public FaceModel
{
public:
    // Looks for face_detection_yunet_2023mar.onnx and face_recognition_sface_2021dec.onnx in `dir`.
    explicit OpenCvFaceModel(const QString &dir);
    ~OpenCvFaceModel() override;

    static QString detectorFile() { return QStringLiteral("face_detection_yunet_2023mar.onnx"); }
    static QString recognizerFile() { return QStringLiteral("face_recognition_sface_2021dec.onnx"); }

    bool modelsFound() const override;
    bool load(QString *error) override;
    void unload() override;
    bool loaded() const override;
    QString modelSha256() const override;
    QList<Detection> detect(const QImage &frame) override;
    FaceCore::Vec embed(const QImage &frame, const Detection &d) override;
    bool eyePatches(const QImage &frame, const Detection &d, QList<float> *left, QList<float> *right) override;
    double sharpness(const QImage &frame, const Detection &d) override;

    // Last timings (ms), for --self-test.
    double detectMs() const { return m_detectMs; }
    double embedMs() const { return m_embedMs; }

private:
    struct Nets;
    QString m_dir;
    std::unique_ptr<Nets> m_nets;
    mutable QString m_sha;
    double m_detectMs = 0;
    double m_embedMs = 0;
};
