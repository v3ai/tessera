#pragma once
#include <QAbstractListModel>
#include <QVariantList>
#include <QVariantMap>

// A list model over QVariantMap rows with a fixed set of keys (the QML roles), optionally
// persisted as a JSON array in a file. Shared by the call log and the favorites.
class MapListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString storagePath READ storagePath WRITE setStoragePath NOTIFY storagePathChanged)
public:
    explicit MapListModel(const QStringList &keys, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_rows.size()); }
    QString storagePath() const { return m_path; }
    // Setting the path loads the file (when it exists) and keeps it saved from then on.
    void setStoragePath(const QString &path);

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE void removeAt(int row);
    Q_INVOKABLE void clear();

signals:
    void countChanged();
    void storagePathChanged();

protected:
    void append(const QVariantMap &row);
    void prepend(const QVariantMap &row);
    void setRows(const QVariantList &rows);
    // Move one row (a real move, so views animate it) and save.
    void moveRow(int from, int to);
    // Replace one row and save.
    void setRow(int row, const QVariantMap &values);
    // Keep only the first `n` rows (the newest, for a log).
    void truncate(int n);
    const QVariantList &rows() const { return m_rows; }
    // Default location below QStandardPaths::AppDataLocation; empty in mock mode (memory only).
    static QString defaultPath(const QString &fileName);
    virtual void loaded() {}   // after a file was read

private:
    void save() const;
    QStringList m_keys;
    QVariantList m_rows;
    QString m_path;
};
