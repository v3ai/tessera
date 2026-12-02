// SPDX-License-Identifier: GPL-3.0-or-later
#include "emojidata.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QFontDatabase>
#include <QGlyphRun>
#include <QGuiApplication>
#include <QTextLayout>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <algorithm>

namespace {
// Seed for a fresh profile, so the first section is not empty.
const char *kSeed[] = { "\U0001F602", "❤️", "\U0001F44D", "\U0001F60A", "\U0001F64F", "\U0001F60D", "\U0001F62D", "\U0001F389" };
}

// True when the fonts the emoji page falls back to draw every code point of `e` (no glyph 0 =
// "tofu" box). Without a GUI application there are no fonts to ask: keep everything.
bool EmojiData::renderable(const QString &e)
{
    if (!QGuiApplication::instance())
        return true;
    static const QString family = QFontDatabase::families().contains(QStringLiteral("Noto Color Emoji"))
        ? QStringLiteral("Noto Color Emoji") : QGuiApplication::font().family();
    static QHash<QString, bool> cache;
    const auto hit = cache.constFind(e);
    if (hit != cache.cend())
        return *hit;
    QFont f(family);
    f.setPixelSize(32);
    QTextLayout layout(e, f);
    layout.beginLayout();
    layout.createLine();
    layout.endLayout();
    bool ok = true;
    const auto runs = layout.glyphRuns();
    if (runs.isEmpty())
        ok = false;
    for (const QGlyphRun &r : runs) {
        for (quint32 g : r.glyphIndexes()) {
            if (g == 0)
                ok = false;
        }
    }
    cache.insert(e, ok);
    return ok;
}

EmojiData::EmojiData(QObject *parent)
    : QObject(parent)
{
    load();
    double w = 0.5;
    for (const char *s : kSeed) {
        m_counts.insert(QString::fromUtf8(s), w);
        w *= 0.95;
    }
    refresh();
}

void EmojiData::load()
{
    QFile f(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/emoji.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : root.value(QStringLiteral("sections")).toArray()) {
        const QJsonObject o = v.toObject();
        Section s;
        s.id = o.value(QStringLiteral("id")).toString();
        s.name = o.value(QStringLiteral("name")).toString();
        for (const QJsonValue &e : o.value(QStringLiteral("emoji")).toArray())
            if (renderable(e.toString()))
                s.emoji.append(e.toString());
        m_data.append(s);
    }
    for (const QJsonValue &t : root.value(QStringLiteral("tones")).toArray())
        m_tones.insert(t.toString());
}

void EmojiData::setRows(int r)
{
    if (r == m_rows || r <= 0)
        return;
    m_rows = r;
    refresh();
}

void EmojiData::setFile(const QString &f)
{
    if (f == m_file)
        return;
    m_file = f;
    emit fileChanged();
    loadCounts();
    refresh();
}

QStringList EmojiData::recent() const
{
    QList<QPair<double, QString>> v;
    for (auto it = m_counts.constBegin(); it != m_counts.constEnd(); ++it)
        v.append({ -it.value(), it.key() });
    std::sort(v.begin(), v.end());
    QStringList out;
    for (const auto &e : std::as_const(v)) {
        if (out.size() >= kRecentMax)
            break;
        if (renderable(e.second))
            out.append(e.second);
    }
    return out;
}

void EmojiData::use(const QString &emoji)
{
    if (emoji.isEmpty())
        return;
    // Decay: older favourites slowly give way to what is used now.
    for (auto it = m_counts.begin(); it != m_counts.end(); ++it)
        it.value() *= 0.97;
    m_counts[emoji] += 1.0;
    // Bound the table.
    if (m_counts.size() > 200) {
        const QStringList keep = recent();
        for (auto it = m_counts.begin(); it != m_counts.end();) {
            if (!keep.contains(it.key()) && it.value() < 0.05)
                it = m_counts.erase(it);
            else
                ++it;
        }
    }
    saveCounts();
    emit recentChanged();
}

void EmojiData::clearRecent()
{
    m_counts.clear();
    saveCounts();
    emit recentChanged();
    refresh();
}

void EmojiData::refresh()
{
    m_cells.clear();
    m_sections.clear();
    auto add = [this](const QString &id, const QString &name, const QStringList &items) {
        QVariantMap s;
        s.insert(QStringLiteral("id"), id);
        s.insert(QStringLiteral("name"), name);
        s.insert(QStringLiteral("start"), m_cells.size());
        s.insert(QStringLiteral("column"), m_cells.size() / m_rows);
        s.insert(QStringLiteral("count"), items.size());
        m_sections.append(s);
        m_cells.append(items);
        while (m_cells.size() % m_rows)
            m_cells.append(QString());
    };
    // At least three columns, so the heading fits before the next section pushes it.
    add(QStringLiteral("recent"), QStringLiteral("Frequently Used"), recent());
    while (m_cells.size() < 3 * m_rows)
        m_cells.append(QString());
    for (const Section &s : std::as_const(m_data))
        add(s.id, s.name, s.emoji);
    emit modelChanged();
}

QStringList EmojiData::toneVariants(const QString &emoji) const
{
    if (!m_tones.contains(emoji))
        return {};
    QStringList out { emoji };
    // Insert the modifier after the first code point; a variation selector there goes away.
    const QList<uint> cps = emoji.toUcs4();
    for (uint tone = 0x1F3FB; tone <= 0x1F3FF; ++tone) {
        QList<uint> seq;
        seq.append(cps.value(0));
        seq.append(tone);
        for (int i = 1; i < cps.size(); ++i) {
            if (i == 1 && cps.at(i) == 0xFE0F)
                continue;
            seq.append(cps.at(i));
        }
        out.append(QString::fromUcs4(reinterpret_cast<const char32_t *>(seq.constData()), seq.size()));
    }
    return out;
}

int EmojiData::sectionAt(int cellIndex) const
{
    int found = 0;
    for (int i = 0; i < m_sections.size(); ++i) {
        if (m_sections.at(i).toMap().value(QStringLiteral("start")).toInt() <= cellIndex)
            found = i;
    }
    return found;
}

int EmojiData::sectionIndex(const QString &id) const
{
    for (int i = 0; i < m_sections.size(); ++i)
        if (m_sections.at(i).toMap().value(QStringLiteral("id")).toString() == id)
            return i;
    return -1;
}

void EmojiData::loadCounts()
{
    if (m_file.isEmpty())
        return;
    QFile f(m_file);
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    m_counts.clear();
    for (auto it = o.constBegin(); it != o.constEnd(); ++it)
        m_counts.insert(it.key(), it.value().toDouble());
    emit recentChanged();
}

void EmojiData::saveCounts() const
{
    if (m_file.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_file).absolutePath());
    QJsonObject o;
    for (auto it = m_counts.constBegin(); it != m_counts.constEnd(); ++it)
        o.insert(it.key(), it.value());
    QSaveFile f(m_file);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}
