// SPDX-License-Identifier: GPL-3.0-or-later
#include "engineendpoint.h"

#include <algorithm>

void Endpointer::reset()
{
    m_elapsed = m_voicedTotal = m_sinceActivity = m_sinceText = 0;
    m_started = false;
}

Endpointer::Result Endpointer::feed(double seconds, bool voiced, bool textChanged, bool hasText)
{
    m_elapsed += seconds;
    if (voiced)
        m_voicedTotal += seconds;
    if (!m_started && (hasText || m_voicedTotal >= m_c.minSpeechSec))
        m_started = true;

    if (voiced || textChanged)
        m_sinceActivity = 0;
    else
        m_sinceActivity += seconds;
    if (textChanged)
        m_sinceText = 0;
    else
        m_sinceText += seconds;

    if (!m_started)
        return m_elapsed >= m_c.noSpeechSec ? NoSpeech : Continue;
    if (m_sinceActivity >= m_c.trailingSilenceSec)
        return EndOfUtterance;
    if (hasText && m_sinceText >= m_c.stallSec)
        return EndOfUtterance;
    if (m_elapsed >= m_c.maxUtteranceSec)
        return MaxLength;
    return Continue;
}

void EnergyGate::reset()
{
    m_floor = 0.003f;
    m_init = false;
}

bool EnergyGate::feed(float blockRms)
{
    if (!m_init) {
        m_floor = std::max(blockRms, 0.0005f);
        m_init = true;
    }
    // The floor follows the quiet level: down quickly, up very slowly (speech must not raise it).
    if (blockRms < m_floor)
        m_floor += (blockRms - m_floor) * 0.2f;
    else
        m_floor += (blockRms - m_floor) * 0.003f;
    const float threshold = std::max(0.006f, m_floor * 3.5f);
    return blockRms > threshold;
}
