// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// End-of-utterance logic of a listen, kept apart from the audio and the recogniser so it can be
// tested with synthetic input. Fed once per audio block with "is there speech energy" and "did the
// recognised text change".
//
//   no speech for noSpeechSec           -> NoSpeech      (empty final result)
//   trailingSilenceSec after the speech -> EndOfUtterance
//   the utterance runs maxUtteranceSec  -> MaxLength     (final result with what was heard)
//   the text stops changing for stallSec while the energy stays up (steady noise) -> EndOfUtterance
class Endpointer
{
public:
    struct Config {
        double trailingSilenceSec = 0.8;
        double maxUtteranceSec = 8.0;
        double noSpeechSec = 5.0;
        double minSpeechSec = 0.15; // voiced time before the energy alone counts as speech
        double stallSec = 2.0;
    };
    enum Result { Continue, EndOfUtterance, NoSpeech, MaxLength };

    Endpointer() = default;
    explicit Endpointer(const Config &c) : m_c(c) {}
    void reset();
    // seconds: block duration; voiced: energy above the noise floor; textChanged: the recogniser
    // produced a new partial text in this block; hasText: the text so far is not empty.
    Result feed(double seconds, bool voiced, bool textChanged, bool hasText);
    bool speechStarted() const { return m_started; }
    double elapsed() const { return m_elapsed; }

private:
    Config m_c;
    double m_elapsed = 0;
    double m_voicedTotal = 0;
    double m_sinceActivity = 0; // seconds without voiced energy / new text
    double m_sinceText = 0;     // seconds without a text change (once speech started)
    bool m_started = false;
};

// Voice activity from the block energy with an adaptive noise floor (tracks the quiet level
// slowly, so a fan or road noise does not read as speech and a quiet room still triggers).
class EnergyGate
{
public:
    void reset();
    // Returns true when the block is clearly above the noise floor.
    bool feed(float blockRms);
    float floor() const { return m_floor; }

private:
    float m_floor = 0.003f;
    bool m_init = false;
};
