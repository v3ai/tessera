// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The App Library's category cards as a model with stable identity: setCards() diffs the new card
// list against the current one by card id and emits moves, inserts, removals and dataChanged,
// never a reset. A Repeater on it keeps its CategoryCard delegates (with all their tiles, icons
// and glass) when a launch only reorders Suggestions or the apps inside a card.
//
// Roles: cardId, title, apps (list of app maps in display order), launchOnly.
class LibraryCardModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Roles { CardIdRole = Qt::UserRole + 1, TitleRole, AppsRole, LaunchOnlyRole };

    explicit LibraryCardModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Cards: [{id, title, apps: [...], launchOnly}] in display order.
    Q_INVOKABLE void setCards(const QVariantList &cards);

Q_SIGNALS:
    void countChanged();
    // The set of cards, a title, or the apps of a category card changed: new things have to be
    // drawn. Not emitted for reorders, nor when the apps of a launchOnly card (Suggestions,
    // Recently Added) change: their tiles show other icons in place.
    void contentChanged();

private:
    struct Card {
        QString id;
        QString title;
        QVariantList apps;
        bool launchOnly = false;
    };
    static QStringList sortedIds(const QVariantList &apps);
    QList<Card> m_cards;
};
