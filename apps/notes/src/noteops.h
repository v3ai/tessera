// NoteOps - pure text operations of the editor (markdown subset), no UI, unit tested.
//
// Every operation that changes text returns an "edit": a map
//   { start, end, insert, selStart, selEnd }
// meaning "replace [start, end) of the document by `insert`, then select [selStart, selEnd)".
// The QML side applies it with TextEdit.remove()/insert()/select(), which keeps the undo
// stack and the scroll position (no whole-document reset). Positions are QString indices,
// exactly what TextEdit uses. An empty map means "nothing to do".
#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQuickTextDocument;

class NoteOps : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit NoteOps(QObject *parent = nullptr) : QObject(parent) {}

    // ---- document facts
    // First non-empty line without markdown markers; empty text gives "New Note".
    Q_INVOKABLE QString title(const QString &text) const;
    // First non-empty line after the title, markers stripped; "" if none.
    Q_INVOKABLE QString snippet(const QString &text) const;
    Q_INVOKABLE QString stripMarkers(const QString &line) const;
    // Line prefix kind: "", "heading", "bullet", "check", "checked".
    Q_INVOKABLE QString lineKind(const QString &line) const;
    Q_INVOKABLE int prefixLength(const QString &line) const;
    Q_INVOKABLE int wordCount(const QString &text) const;

    // ---- formatting (selection [selStart, selEnd], equal = caret)
    // marker: "**" bold, "_" italic.
    Q_INVOKABLE QVariantMap toggleWrap(const QString &text, int selStart, int selEnd, const QString &marker) const;
    // kind: "heading", "bullet", "check". Applies to every line the selection touches; if all
    // of them already have it, removes it.
    Q_INVOKABLE QVariantMap toggleLine(const QString &text, int selStart, int selEnd, const QString &kind) const;
    // Return key at the caret: continues a list, ends it on an empty item. {} = default newline.
    Q_INVOKABLE QVariantMap enter(const QString &text, int pos) const;
    // Active formats at the selection, for the toolbar: {bold, italic, heading, bullet, check}.
    Q_INVOKABLE QVariantMap activeFormats(const QString &text, int selStart, int selEnd) const;

    // ---- checklist
    // [{ start, mark, checked }] one entry per checklist line; `mark` is the index of the
    // x / space character inside the brackets (replace one char there to toggle).
    Q_INVOKABLE QVariantList checklistItems(const QString &text) const;
    Q_INVOKABLE QVariantMap toggleCheckAt(const QString &text, int mark) const;
    // Removes every checked line.
    Q_INVOKABLE QVariantMap clearChecked(const QString &text) const;
    Q_INVOKABLE int checkedCount(const QString &text) const;
    Q_INVOKABLE int checklistCount(const QString &text) const;

    // ---- undo
    // Applies an edit to the editor's document as ONE undo step (the remove and the insert share
    // an edit block). Returns false for an empty edit. The caller sets the selection afterwards.
    Q_INVOKABLE bool applyToDocument(QQuickTextDocument *doc, const QVariantMap &edit) const;
    // Ends the current typing group: the next keystroke starts a new undo step (typing is
    // otherwise merged into one step until a newline).
    Q_INVOKABLE void breakUndoGroup(QQuickTextDocument *doc) const;

private:
    static QVariantMap edit(int start, int end, const QString &insert, int selStart, int selEnd);
};
