// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

// EmojiData - the emoji page's data (docs/specs/keyboard.md 2.13): sections from
// assets/emoji.json (generated from Unicode's emoji-test.txt by tools/gen-emoji.py),
// laid out as a column-major grid of `rows` rows where every section starts on a new
// column, plus the "frequently used" section (top 30 by use count with decay).
class EmojiData : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int rows READ rows WRITE setRows NOTIFY modelChanged)
    Q_PROPERTY(QStringList cells READ cells NOTIFY modelChanged)           // "" = padding
    Q_PROPERTY(QVariantList sections READ sections NOTIFY modelChanged)    // [{id, name, start, column}]
    Q_PROPERTY(QStringList recent READ recent NOTIFY recentChanged)
    // Where use counts persist ("" = memory only: mock / ephemeral sessions).
    Q_PROPERTY(QString file READ file WRITE setFile NOTIFY fileChanged)

public:
    explicit EmojiData(QObject *parent = nullptr);

    static constexpr int kRecentMax = 30;

    int rows() const { return m_rows; }
    void setRows(int r);
    QStringList cells() const { return m_cells; }
    QVariantList sections() const { return m_sections; }
    QStringList recent() const;
    QString file() const { return m_file; }
    void setFile(const QString &f);

    // Count a use (frequently used); the grid picks it up on the next refresh().
    Q_INVOKABLE void use(const QString &emoji);
    // Rebuild the grid (call when the page opens).
    Q_INVOKABLE void refresh();
    Q_INVOKABLE bool hasTones(const QString &emoji) const { return m_tones.contains(emoji); }
    Q_INVOKABLE QStringList toneVariants(const QString &emoji) const;
    // Index of the section containing cell `index`.
    Q_INVOKABLE int sectionAt(int cellIndex) const;
    Q_INVOKABLE int sectionIndex(const QString &id) const;
    Q_INVOKABLE void clearRecent();

Q_SIGNALS:
    void modelChanged();
    void recentChanged();
    void fileChanged();

private:
    static bool renderable(const QString &e);
    void load();
    void loadCounts();
    void saveCounts() const;

    struct Section { QString id, name; QStringList emoji; };
    int m_rows = 5;
    QList<Section> m_data;
    QSet<QString> m_tones;
    QHash<QString, double> m_counts;
    QStringList m_cells;
    QVariantList m_sections;
    QString m_file;
};
