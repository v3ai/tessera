// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QImage>
#include <QSize>
#include <QString>

// Deterministic fake library for TESSERA_MOCK=1: paths look like "mock:17", the pictures are
// painted procedurally (no files, no network) at whatever size is asked for.
namespace MockData {

constexpr int kLiveCount = 220;
constexpr int kDeletedFirst = 900; // mock ids 900.. start in Recently Deleted
constexpr int kDeletedCount = 4;

inline bool isMockPath(const QString &p) { return p.startsWith(QLatin1String("mock:")); }
int idOf(const QString &path);
QString pathOf(int id);
QSize nativeSize(int id);
QDateTime dateOf(int id);
// "Now" in mock mode (fixed so tests and screenshots are deterministic).
QDateTime now();
bool isCamera(int id);
bool isFavorite(int id);
QDateTime deletedAt(int id);
// Paints photo `id` at `size` (any size; the composition is resolution independent).
QImage render(int id, const QSize &size);

} // namespace MockData
