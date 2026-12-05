// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QVideoFrame>

// "Has the picture settled?": a camera behind the software ISP starts dark and tinted while its
// auto exposure / white balance walk to the scene, one step per frame. The Camera app covers that
// stretch (the last session's snapshot, dimmed) and fades into the live preview once the brightness
// and the colour balance of consecutive frames stop changing.
namespace framesettle {

// Mean colour of a frame, from a sparse grid of samples (cheap on any frame size). r, g, b and
// luma are 0..1.
struct FrameStats {
    bool valid = false;
    double r = 0, g = 0, b = 0;
    double luma = 0;
};

// Samples `frame` (maps it read-only; any thread). Not valid for formats it does not know.
FrameStats sample(const QVideoFrame &frame);

// Feeds frame statistics one by one; settled() turns true once `steady` consecutive frames (after
// at least `minFrames`) each differ from their predecessor by less than the tolerances, and the
// picture is not still dark. It stays true until reset().
class Detector
{
public:
    struct Params {
        int minFrames = 4;          // never settled before this many frames
        int steady = 3;             // consecutive quiet frames needed
        double lumaTolerance = 0.06;    // relative change of the mean luma between two frames
        double chromaTolerance = 0.05;  // relative change of r/g and b/g between two frames
        double darkLuma = 0.08;     // below this the picture is still "dark": not settled
    };
    Detector() = default;
    explicit Detector(const Params &p) : m_p(p) { }

    bool feed(const FrameStats &s);
    bool settled() const { return m_settled; }
    int frames() const { return m_frames; }
    void reset();

private:
    Params m_p;
    FrameStats m_prev;
    int m_frames = 0;
    int m_quiet = 0;
    bool m_settled = false;
};

} // namespace framesettle
