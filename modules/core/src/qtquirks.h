// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QtGlobal>

namespace tessera {

// Workarounds for one Qt release, applied by every process that runs QML (shell, Kit app host,
// tessera-qmltest, tessera-shot) before its QML engine exists. Each names the Qt version it
// targets and matches the version of the Qt library loaded at run time (qVersion()), not the one
// built against: a distribution updates Qt under an installed Vera.
//
// Qt 6.12.1 (Alpine edge, 2026-12-07): JavaScript functions miscompiled by the V4 baseline JIT
// once they are hot. Assignments inside them (`toastText = text`, `_holding = want`) leave the
// wrong value behind, so a function behaves for its first few calls and then not: the lock
// screen cover stopped following the unlock swipe, OSD toasts showed no text, the wallpaper never
// retained the tilt sensor. All of it passes with the interpreter (QV4_FORCE_INTERPRETER=1) and on
// 6.12.0; the likely cause is qtdeclarative 5f22a7236a "V4: Keep the accumulator intact across
// the JIT's SetLookup". Bindings compiled ahead of time (qmlcachegen) are native code and do not
// use the JIT, so the interpreter costs little. An explicit QV4_FORCE_INTERPRETER is kept.
inline void applyQtQuirks()
{
    if (qstrcmp(qVersion(), "6.12.1") == 0 && !qEnvironmentVariableIsSet("QV4_FORCE_INTERPRETER"))
        qputenv("QV4_FORCE_INTERPRETER", "1");
}

} // namespace tessera
