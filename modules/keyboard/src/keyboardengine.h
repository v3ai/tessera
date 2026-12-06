// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QPointF>
#include <QRectF>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include <future>

#include "kbdictation.h"
#include "wordpredictor.h"

// KeyboardEngine - the brain of the Tessera on-screen keyboard (spec docs/specs/keyboard.md).
//
// It owns layouts and geometry (computed from `width`), the per-touch state machine
// (commit on lift, slide correction, rollover, cancel above the panel), shift / caps
// lock / auto-capitalisation, layer switching with auto-return, delete repeat,
// double-space full stop, long-press alternates, the space-bar trackpad and the
// predictive bar with auto-correction.
//
// It never talks to an input method itself: output goes out through signals
// (commitText, deleteBackward, keyAction), which Keyboard.qml routes to
// InputContext or, in tests and tools, to a plain TextInput. The text around the
// caret comes in through `surroundingText` / `cursorPosition` / `anchorPosition`.
//
// Coordinates are panel-local points: y 0 is the top of the predictive bar (or of
// the key area when there is no bar).
class KeyboardEngine : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // ---- configuration
    Q_PROPERTY(qreal width READ width WRITE setWidth NOTIFY layoutChanged)
    Q_PROPERTY(int hints READ hints WRITE setHints NOTIFY hintsChanged)
    Q_PROPERTY(int enterKeyType READ enterKeyType WRITE setEnterKeyType NOTIFY returnKeyChanged)
    Q_PROPERTY(QString enterKeyLabel READ enterKeyLabel WRITE setEnterKeyLabel NOTIFY returnKeyChanged)
    // -1 = derive from the key type (Search / Send auto-enable), 0 = never, 1 = always.
    Q_PROPERTY(int returnKeyAutoEnable READ returnKeyAutoEnable WRITE setReturnKeyAutoEnable NOTIFY returnKeyChanged)
    Q_PROPERTY(bool returnKeyAllowed READ returnKeyAllowed WRITE setReturnKeyAllowed NOTIFY returnKeyChanged)
    Q_PROPERTY(QString surroundingText READ surroundingText WRITE setSurroundingText NOTIFY contextChanged)
    Q_PROPERTY(int cursorPosition READ cursorPosition WRITE setCursorPosition NOTIFY contextChanged)
    Q_PROPERTY(int anchorPosition READ anchorPosition WRITE setAnchorPosition NOTIFY contextChanged)
    Q_PROPERTY(bool contextKnown READ contextKnown WRITE setContextKnown NOTIFY contextChanged)
    // The owner of the field answers later (a Wayland client, or any field behind the input
    // context): text and caret updates that arrive together are handled once, and the
    // predictive bar is looked up after the key went out instead of in front of it.
    // false (default): everything happens inside the call (in-process `target` fields).
    Q_PROPERTY(bool asynchronous READ asynchronous WRITE setAsynchronous NOTIFY settingsChanged)
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(QStringList languages READ languages WRITE setLanguages NOTIFY languageChanged)
    Q_PROPERTY(bool systemDictionary READ systemDictionary WRITE setSystemDictionary NOTIFY languageChanged)
    Q_PROPERTY(QString learnedFile READ learnedFile WRITE setLearnedFile NOTIFY learnedFileChanged)
    // Settings (docs/specs/keyboard.md 2.23).
    Q_PROPERTY(bool autoCapitalization MEMBER m_autoCap NOTIFY settingsChanged)
    Q_PROPERTY(bool autoCorrection MEMBER m_autoCorrect NOTIFY settingsChanged)
    Q_PROPERTY(bool capsLockEnabled MEMBER m_capsLockEnabled NOTIFY settingsChanged)
    Q_PROPERTY(bool predictive READ predictive WRITE setPredictive NOTIFY layoutChanged)
    Q_PROPERTY(bool characterPreview MEMBER m_characterPreview NOTIFY settingsChanged)
    Q_PROPERTY(bool periodShortcut MEMBER m_periodShortcut NOTIFY settingsChanged)
    Q_PROPERTY(bool smartPunctuation MEMBER m_smartPunctuation NOTIFY settingsChanged)
    Q_PROPERTY(bool emojiAllowed READ emojiAllowed WRITE setEmojiAllowed NOTIFY layoutChanged)
    // Trackpad: true = emit arrow keys (Wayland clients); false = the owner moves the caret
    // itself from trackpadOffset (in-process fields).
    Q_PROPERTY(bool trackpadArrowKeys MEMBER m_trackpadArrowKeys NOTIFY settingsChanged)

    // ---- layout (read only)
    Q_PROPERTY(QString layer READ layer WRITE setLayer NOTIFY layoutChanged)
    Q_PROPERTY(QString keyboardType READ keyboardType NOTIFY layoutChanged)
    Q_PROPERTY(QVariantList keys READ keys NOTIFY layoutChanged)
    Q_PROPERTY(bool barVisible READ barVisible NOTIFY layoutChanged)
    Q_PROPERTY(qreal barHeight READ barHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal keyAreaTop READ keyAreaTop NOTIFY layoutChanged)
    Q_PROPERTY(qreal keyAreaHeight READ keyAreaHeight CONSTANT)
    Q_PROPERTY(qreal stripHeight READ stripHeight CONSTANT)
    Q_PROPERTY(qreal homeIndicatorHeight READ homeIndicatorHeight WRITE setHomeIndicatorHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal totalHeight READ totalHeight NOTIFY layoutChanged)
    Q_PROPERTY(bool isPad READ isPad NOTIFY layoutChanged)
    Q_PROPERTY(bool secure READ secure NOTIFY layoutChanged)
    Q_PROPERTY(bool emojiButtonVisible READ emojiButtonVisible NOTIFY layoutChanged)
    Q_PROPERTY(bool globeVisible READ globeVisible NOTIFY layoutChanged)
    // The microphone button at the bottom right (dictation). Its touch area is exactly the
    // drawn circle: micButtonRect (content coordinates), nothing around it.
    Q_PROPERTY(bool micVisible READ micVisible NOTIFY layoutChanged)
    Q_PROPERTY(QRectF micButtonRect READ micButtonRect NOTIFY layoutChanged)
    Q_PROPERTY(KbDictation *dictation READ dictation CONSTANT)
    Q_PROPERTY(QString spaceLabel READ spaceLabel NOTIFY languageChanged)

    // ---- state (read only)
    Q_PROPERTY(QString shiftState READ shiftState NOTIFY shiftStateChanged) // off | shifted | capsLock
    Q_PROPERTY(bool shiftEnabled READ shiftEnabled NOTIFY layoutChanged)
    Q_PROPERTY(QString returnLabel READ returnLabel NOTIFY returnKeyChanged)  // "" = return glyph
    Q_PROPERTY(bool returnAction READ returnAction NOTIFY returnKeyChanged)
    Q_PROPERTY(bool returnEnabled READ returnEnabled NOTIFY returnKeyChanged)
    Q_PROPERTY(QVariantList pressedKeys READ pressedKeys NOTIFY pressedChanged)
    Q_PROPERTY(bool stripLeftPressed READ stripLeftPressed NOTIFY pressedChanged)
    Q_PROPERTY(bool stripRightPressed READ stripRightPressed NOTIFY pressedChanged)
    Q_PROPERTY(int pressedCandidate READ pressedCandidate NOTIFY pressedChanged)
    Q_PROPERTY(int previewKey READ previewKey NOTIFY previewChanged)
    Q_PROPERTY(QString previewText READ previewText NOTIFY previewChanged)
    Q_PROPERTY(bool alternatesVisible READ alternatesVisible NOTIFY alternatesChanged)
    Q_PROPERTY(QVariantList alternates READ alternates NOTIFY alternatesChanged) // [{text, x, y, width, height}]
    Q_PROPERTY(QRectF alternatesRect READ alternatesRect NOTIFY alternatesChanged)
    Q_PROPERTY(int alternatesKey READ alternatesKey NOTIFY alternatesChanged)
    Q_PROPERTY(int alternatesIndex READ alternatesIndex NOTIFY alternatesChanged)
    Q_PROPERTY(bool trackpadActive READ trackpadActive NOTIFY trackpadChanged)
    Q_PROPERTY(bool trackpadExtend READ trackpadExtend NOTIFY trackpadChanged)
    Q_PROPERTY(QPointF trackpadOffset READ trackpadOffset NOTIFY trackpadMoved)
    Q_PROPERTY(QStringList candidates READ candidates NOTIFY candidatesChanged)       // 3 slots, "" = empty
    Q_PROPERTY(int highlightedCandidate READ highlightedCandidate NOTIFY candidatesChanged)
    Q_PROPERTY(QString currentWord READ currentWord NOTIFY candidatesChanged)
    Q_PROPERTY(bool deleteRepeating READ deleteRepeating NOTIFY pressedChanged)
    // End-to-end test hook: TESSERA_KEYBOARD_SELFTYPE (empty unless set).
    Q_PROPERTY(QString selfTypeText READ selfTypeText CONSTANT)
    // Caret hook: after the self-typed text, N Left arrow keys (as the space-bar trackpad
    // sends them), then one "X": TESSERA_KEYBOARD_SELFTYPE_LEFT (0 unless set).
    Q_PROPERTY(int selfTypeLeft READ selfTypeLeft CONSTANT)
    // Budget for the self-typing call itself: TESSERA_KEYBOARD_SELFTYPE_MAX_MS (0 = none).
    // Typing must not wait for the client; Keyboard.qml logs when the call took longer.
    Q_PROPERTY(int selfTypeMaxMs READ selfTypeMaxMs CONSTANT)
    // Diagnosis only: TESSERA_KEYBOARD_QT_IM_EVENTS=1 sends text to Qt clients as input
    // method events again (the path that blocks the shell until the client has answered).
    Q_PROPERTY(bool qtInputMethodEvents READ qtInputMethodEvents CONSTANT)

public:
    enum Shift { ShiftOff, ShiftOn, CapsLock };
    Q_ENUM(Shift)

    explicit KeyboardEngine(QObject *parent = nullptr);
    ~KeyboardEngine() override;

    // Metrics (docs/specs/keyboard.md 2.2).
    static constexpr qreal kBarHeight = 44;
    static constexpr qreal kKeyAreaHeight = 216;
    static constexpr qreal kStripHeight = 63;
    static constexpr qreal kSideInset = 3;
    // Strip buttons (emoji / globe at the left, hide at the right): the glyph's 40 pt
    // circle is centred kStripButtonCenterX from its screen edge (KbStyle.stripButton*).
    // A touch counts from the screen edge to kStripButtonReach past the centre: the
    // circle plus a 12 pt margin, never the empty middle of the strip.
    static constexpr qreal kStripButtonCenterX = 42;
    static constexpr qreal kStripButtonReach = 32;
    static constexpr qreal kGap = 6;
    static constexpr qreal kKeyHeight = 42;
    static constexpr qreal kRowPitch = 54;
    static constexpr qreal kCancelAbove = 20;
    // Strip buttons (KbStyle.stripButton*): diameter, centre from the side and from the strip top.
    static constexpr qreal kStripButton = 40;
    static constexpr qreal kStripButtonCenterY = 22;
    static constexpr qreal kFunctionSlop = 20;
    static constexpr int kGhostMs = 30;
    static constexpr qreal kGhostDistance = 4;
    static constexpr int kAlternatesHoldMs = 450;
    static constexpr int kSpaceHoldMs = 500;
    static constexpr qreal kSpaceHoldSlop = 10;
    static constexpr int kDoubleShiftMs = 350;
    static constexpr int kDoubleSpaceMs = 600;
    static constexpr int kDeleteFirstRepeatMs = 500;
    static constexpr int kDeleteRepeatMs = 100;
    static constexpr int kDeleteWordAfterMs = 2000;
    static constexpr int kDeleteWordRepeatMs = 200;
    static constexpr qreal kAltCellWidth = 37;
    static constexpr qreal kAltCellHeight = 50;
    static constexpr qreal kAltCancelBelow = 54;
    static constexpr qreal kTrackpadStepX = 8;
    static constexpr qreal kTrackpadStepY = 22;
    static constexpr int kCandidateDelayMs = 30;
    static constexpr int kMaxPendingEchoes = 64;
    static constexpr int kResyncMs = 250;

    qreal width() const { return m_width; }
    void setWidth(qreal w);
    int hints() const { return m_hints; }
    void setHints(int h);
    int enterKeyType() const { return m_enterKeyType; }
    void setEnterKeyType(int t);
    QString enterKeyLabel() const { return m_enterKeyLabel; }
    void setEnterKeyLabel(const QString &l);
    int returnKeyAutoEnable() const { return m_returnAutoEnable; }
    void setReturnKeyAutoEnable(int v);
    bool returnKeyAllowed() const { return m_returnAllowed; }
    void setReturnKeyAllowed(bool v);
    QString surroundingText() const { return m_text; }
    void setSurroundingText(const QString &t);
    int cursorPosition() const { return m_cursor; }
    void setCursorPosition(int c);
    int anchorPosition() const { return m_anchor; }
    void setAnchorPosition(int a);
    bool contextKnown() const { return m_contextKnown; }
    void setContextKnown(bool k);
    bool asynchronous() const { return m_asynchronous; }
    void setAsynchronous(bool on);
    QString language() const { return m_language; }
    void setLanguage(const QString &l);
    QStringList languages() const { return m_languages; }
    void setLanguages(const QStringList &l);
    bool systemDictionary() const { return m_systemDictionary; }
    void setSystemDictionary(bool on);
    QString learnedFile() const { return m_learnedFile; }
    void setLearnedFile(const QString &f);
    bool predictive() const { return m_predictive; }
    void setPredictive(bool on);
    bool emojiAllowed() const { return m_emojiAllowed; }
    void setEmojiAllowed(bool on);

    QString layer() const { return m_layer; }
    void setLayer(const QString &l);
    QString keyboardType() const { return m_type; }
    QVariantList keys() const { return m_keyList; }
    bool barVisible() const;
    qreal barHeight() const { return barVisible() ? kBarHeight : 0; }
    // The emoji page keeps the bar's band (same total height as letters with bar).
    qreal keyAreaTop() const { return (barVisible() || m_layer == QLatin1String("emoji")) ? kBarHeight : 0; }
    qreal keyAreaHeight() const { return kKeyAreaHeight; }
    qreal stripHeight() const { return kStripHeight; }
    qreal homeIndicatorHeight() const { return m_homeIndicator; }
    void setHomeIndicatorHeight(qreal h);
    qreal totalHeight() const;
    bool isPad() const;
    bool secure() const;
    bool emojiButtonVisible() const;
    bool micVisible() const;
    QRectF micButtonRect() const;
    KbDictation *dictation() const { return m_dictation; }
    bool globeVisible() const;
    QString spaceLabel() const { return m_layout.value(QStringLiteral("spaceLabel")).toString(); }

    QString shiftState() const;
    bool shiftEnabled() const;
    QString returnLabel() const;
    bool returnAction() const;
    bool returnEnabled() const;
    QVariantList pressedKeys() const;
    bool stripLeftPressed() const;
    bool stripRightPressed() const;
    int pressedCandidate() const;
    int previewKey() const { return m_previewKey; }
    QString previewText() const;
    bool alternatesVisible() const { return m_altKey >= 0; }
    QVariantList alternates() const { return m_altCells; }
    QRectF alternatesRect() const { return m_altRect; }
    int alternatesKey() const { return m_altKey; }
    int alternatesIndex() const { return m_altIndex; }
    bool trackpadActive() const { return m_trackpadTouch >= 0; }
    bool trackpadExtend() const { return m_trackpadExtend; }
    QPointF trackpadOffset() const { return m_trackpadOffset; }
    QStringList candidates() const { return m_candidates; }
    int highlightedCandidate() const { return m_highlighted; }
    QString currentWord() const;
    bool deleteRepeating() const { return m_deleteTimer.isActive(); }
    static QString selfTypeText() { return qEnvironmentVariable("TESSERA_KEYBOARD_SELFTYPE"); }
    static int selfTypeLeft() { return qEnvironmentVariableIntValue("TESSERA_KEYBOARD_SELFTYPE_LEFT"); }
    static int selfTypeMaxMs() { return qEnvironmentVariableIntValue("TESSERA_KEYBOARD_SELFTYPE_MAX_MS"); }
    static bool qtInputMethodEvents() { return qEnvironmentVariableIntValue("TESSERA_KEYBOARD_QT_IM_EVENTS") > 0; }

    // Hit testing: index into `keys`, or -1. Only the key area maps to keys.
    Q_INVOKABLE int keyAt(qreal x, qreal y) const;
    Q_INVOKABLE int keyIndex(const QString &id) const;
    Q_INVOKABLE QRectF keyRect(const QString &id) const;
    // Region of a point: "bar", "keys", "strip", "none" (home-indicator zone / outside).
    Q_INVOKABLE QString regionAt(qreal x, qreal y) const;
    // Strip button under a point: "left" (emoji / globe), "right" (hide) or "" (none,
    // also when that button is not shown).
    Q_INVOKABLE QString stripButtonAt(qreal x, qreal y) const;

    // Touch input (each finger independent).
    Q_INVOKABLE void touchDown(int id, qreal x, qreal y);
    Q_INVOKABLE void touchMove(int id, qreal x, qreal y);
    Q_INVOKABLE void touchUp(int id, qreal x, qreal y);
    Q_INVOKABLE void touchCancel(int id);
    // Cancels every touch, preview, alternates strip and the trackpad (hide, field change).
    Q_INVOKABLE void cancelAll();
    // A (new) field got the keyboard: default layer for its type, shift reset, auto-cap.
    Q_INVOKABLE void reset();

    // Direct actions (emoji page, tools).
    Q_INVOKABLE void tapCandidate(int slot);
    Q_INVOKABLE void typeText(const QString &text);    // as if typed by keys (auto-cap, predictions)
    Q_INVOKABLE void commitEmoji(const QString &emoji);
    // Dictated words: a separating space before them, capitalised when shift is on.
    Q_INVOKABLE void commitDictation(const QString &text);
    Q_INVOKABLE void deletePressed();                   // delete once + start repeat
    Q_INVOKABLE void deleteReleased();
    Q_INVOKABLE void nextLanguage();
    Q_INVOKABLE void reloadLearned();

    // An input method query on the focused field (Qt::InputMethodQuery, e.g. Qt.ImEnterKeyType),
    // for Keyboard.qml: QInputMethod::queryFocusObject() is not invokable from QML in Qt 6.
    Q_INVOKABLE static QVariant focusQuery(int query);
    // Text-input protocol of the focused Wayland client: "qt" (qt_text_input_method_v1),
    // "v2", "v3", or "" for an in-process field. Keyboard.qml routes by it: Qt's compositor
    // blocks the GUI thread on every input method event it sends over the Qt protocol until
    // the client has answered, so those clients get their text as key events instead.
    Q_INVOKABLE static QString focusProtocol();
    // Commits `text` to the focused Qt client as an input method event, written straight to
    // its qt_text_input_method_v1 object (start_input_method_event + end_input_method_event)
    // without Qt's compositor in between. For text a key event cannot carry (emoji: Qt's
    // text items do not insert a key's text that starts with half a surrogate pair). Qt's
    // own path cannot be used for it: besides blocking, it hands every input method event
    // to the seat's text-input-v3 object once one exists, whatever protocol the focused
    // client speaks, and the event is lost. False when the client has no such object.
    Q_INVOKABLE static bool commitToQtClient(const QString &text);
    // True when a deletion may go out as "delete surrounding text": the owner has echoed
    // one of our edits since it got the keyboard (it really reports the text around its
    // caret; a terminal never does, and the compositor may still hold the previous
    // client's text) and its view of the text matches ours. Otherwise the deletion must
    // be sent as Backspace key presses, which every client understands.
    Q_INVOKABLE bool surroundingDeleteSafe();
    // Applies context updates and bar lookups that are still pending (tests, tools).
    Q_INVOKABLE void flush();
    // Monotonic time in ms with sub-millisecond resolution (tools/kb-type-probe.qml).
    Q_INVOKABLE double monotonicMs() const { return m_clock.nsecsElapsed() / 1e6; }
    // GUI-thread stall watch for tools/kb-type-probe.qml: a precise 1 ms timer whose late
    // ticks (> thresholdMs) are counted as time the thread was busy. stallWatch(0) stops it
    // and returns { count, totalMs, maxMs }.
    Q_INVOKABLE QVariantMap stallWatch(double thresholdMs);

Q_SIGNALS:
    void layoutChanged();
    void hintsChanged();
    void returnKeyChanged();
    void contextChanged();
    void languageChanged();
    void learnedFileChanged();
    void settingsChanged();
    void shiftStateChanged();
    void pressedChanged();
    void previewChanged();
    void alternatesChanged();
    void trackpadChanged();
    void trackpadMoved();
    void candidatesChanged();

    // Output.
    void commitText(const QString &text);
    // Remove `count` UTF-16 units before the caret. count <= 0: one backspace key press
    // (the field deletes its selection or one grapheme). `keyPresses` is the same edit
    // expressed as backspace presses, for clients that report no surrounding text.
    void deleteBackward(int count, int keyPresses);
    void keyAction(int key, int modifiers);
    void hideRequested();
    // Feedback hooks: sound = "letter" | "delete" | "modifier"; haptic = "selection" | "impact".
    void keySound(const QString &sound);
    void haptic(const QString &kind);
    void languageSwitched(const QString &name);
    void emojiUsed(const QString &emoji);

private:
    struct Key {
        QString id, type, text, label, sub;
        QRectF rect, hit;
        QStringList alternates;
        int row = 0;
    };
    enum class TouchKind { Dead, Key, Bar, StripLeft, StripRight };
    struct Touch {
        int id = 0;
        TouchKind kind = TouchKind::Dead;
        int key = -1;             // current key
        int startKey = -1;        // key under the finger at touch-down
        QPointF start, last;
        qint64 lastMs = 0;
        bool consumed = false;    // committed by rollover
        bool cancelled = false;   // slid away (return / delete)
        bool fromSlide = false;   // started on shift / mode and slid onto a character
        QString slideFrom;        // "shift" | "mode" | "symbols"
        int slot = -1;            // bar slot
        bool holdArmed = false;
        bool lettersTyped = false; // shift touch: letters typed while held
    };

    void buildLayout();
    void addKey(QVector<Key> &out, const QString &id, const QString &type, const QString &text,
                const QString &label, qreal x, qreal y, qreal w, qreal h, int row);
    void computeHitRegions(QVector<Key> &keys) const;
    QString typeForHints() const;
    QStringList rowChars(const QString &layer, int row) const;
    QStringList alternatesFor(const QString &text) const;
    bool lettersLayer() const { return m_layer == QLatin1String("letters"); }
    QString keyText(int index) const;
    bool isCharKey(int index) const;

    Touch *touch(int id);
    void endTouch(int id);
    void commitKey(int index, Touch *t);
    void insertText(const QString &text, bool fromSpace = false);
    // Output helpers: emit the edit and keep m_before in step. A synchronous owner (an
    // in-process field) updates the context during the emit; an asynchronous one (a
    // Wayland client) later - until then the expected text is used.
    void outCommit(const QString &text);
    void outDelete(int count, int keyPresses);
    QString contextBefore() const { return m_text.left(qBound(0, m_cursor, int(m_text.size()))); }
    void applyAutoCorrection();
    void handleFunctionDown(Touch &t);
    void doReturn();
    void deleteOnce(bool word);
    void onDeleteTimer();
    void setShift(Shift s, bool automatic = false);
    void shiftTapped();
    void updateAutoCap();
    bool autoCapAllowed() const;
    bool autoCorrectAllowed() const;
    bool doubleSpaceAllowed() const;
    QString before() const { return m_before; }
    void syncBeforeFromContext();
    void contextWritten();
    void flushContext();
    void flushCandidates();
    void computeCandidates();
    void expectEcho(const QString &before);
    void adoptContext(const QString &before);
    void resyncContext();
    void setPreview(int key);
    void showAlternates(int touchId);
    void hideAlternates();
    void updateAlternatesHighlight(const QPointF &p);
    void enterTrackpad(int touchId);
    void exitTrackpad();
    void moveTrackpad(Touch &t, const QPointF &p, qint64 nowMs);
    void updateCandidates();
    void setCandidates(const QStringList &c, int highlighted);
    void emitPressed();
    bool micHit(qreal x, qreal y) const;
    void ensureDictionary();
    void saveLearned();
    void loadLayout();
    qint64 now() const { return m_clock.elapsed(); }

    // configuration
    qreal m_width = 393;
    int m_hints = 0;
    int m_enterKeyType = 0;
    QString m_enterKeyLabel;
    int m_returnAutoEnable = -1;
    bool m_returnAllowed = true;
    QString m_text;
    int m_cursor = 0;
    int m_anchor = 0;
    bool m_contextKnown = false;
    bool m_asynchronous = false;
    QString m_language = QStringLiteral("en_US");
    QStringList m_languages { QStringLiteral("en_US") };
    bool m_systemDictionary = false;
    QString m_learnedFile;
    bool m_autoCap = true;
    bool m_autoCorrect = true;
    bool m_capsLockEnabled = true;
    bool m_predictive = true;
    bool m_characterPreview = true;
    bool m_periodShortcut = true;
    bool m_smartPunctuation = true;
    bool m_emojiAllowed = true;
    bool m_trackpadArrowKeys = true;
    qreal m_homeIndicator = 21;

    // layout
    QJsonObject m_layout;
    QString m_layer = QStringLiteral("letters");
    QString m_type = QStringLiteral("default");
    QVector<Key> m_keys;
    QVariantList m_keyList;

    // touches
    QElapsedTimer m_clock;
    QHash<int, Touch> m_touches;
    QList<int> m_touchOrder;          // touch-down order
    qint64 m_lastDownMs = -1000;
    QPointF m_lastDownPos;
    int m_previewKey = -1;
    int m_previewTouch = -1;
    QTimer m_holdTimer;
    int m_holdTouch = -1;

    // shift
    Shift m_shift = ShiftOff;
    bool m_shiftAuto = false;
    qint64 m_lastShiftDownMs = -1000;
    int m_shiftHeldTouch = -1;

    // layers
    bool m_autoReturn = false;

    // text tracking
    QString m_before;                 // text before the caret (context or our own shadow)
    qint64 m_lastSpaceMs = -1000;
    bool m_selfEdit = false;
    bool m_contextTouched = false;    // the context changed during our own emit
    bool m_contextDirty = false;      // asynchronous: a context write waits for flushContext()
    QTimer m_contextTimer;
    // Text before the caret after each of our own edits the owner has not reported back
    // yet, oldest first. A report equal to one of them is an echo, not a change by the user.
    QStringList m_pendingEchoes;
    bool m_contextEchoed = false;     // the owner echoed an edit since reset()
    QTimer m_resyncTimer;             // an unexpected report while echoes are pending

    // delete
    QTimer m_deleteTimer;
    QElapsedTimer m_deleteHeld;
    int m_deleteTouch = -1;

    // alternates
    int m_altKey = -1;
    int m_altTouch = -1;
    QVariantList m_altCells;
    QStringList m_altTexts;
    QRectF m_altRect;
    int m_altIndex = -1;

    // trackpad
    int m_trackpadTouch = -1;
    bool m_trackpadExtend = false;
    QPointF m_trackpadOffset;
    QPointF m_trackpadAccum;
    qreal m_trackpadSpeed = 0;

    // stall watch (tools)
    QTimer *m_stallTimer = nullptr;
    double m_stallThreshold = 0;
    double m_stallLast = 0;
    int m_stallCount = 0;
    double m_stallTotal = 0;
    double m_stallMax = 0;

    // predictions
    WordPredictor m_predictor;
    KbDictation *m_dictation = nullptr;
    bool m_dictionaryLoaded = false;
    // The word list loads on a worker thread as soon as language and dictionary settle
    // (the system dictionary is ~80k lines); the first lookup takes it, or waits for it.
    void scheduleDictionary();
    void startDictionaryJob();
    QTimer m_dictionaryTimer;
    std::future<WordPredictor> m_dictionaryJob;
    QString m_jobLanguage;
    bool m_jobSystemDictionary = false;
    bool m_candidatesDirty = false;   // asynchronous: the bar lookup waits for the timer
    QTimer m_candidateTimer;
    QStringList m_candidates { QString(), QString(), QString() };
    int m_highlighted = -1;
    QString m_correctionOriginal;     // after an auto-correction: the word as typed
    QString m_correctionApplied;      //   and what replaced it
    QString m_correctionBoundary;     //   and the boundary typed after it
    bool m_correctionReopened = false;
};
