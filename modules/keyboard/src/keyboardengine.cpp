// SPDX-License-Identifier: GPL-3.0-or-later
#include "keyboardengine.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QInputMethod>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLineF>
#include <QLocale>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTextBoundaryFinder>
#include <QTextStream>
#include <QtMath>
#include <QtWaylandCompositor/QWaylandClient>
#include <QtWaylandCompositor/QWaylandQuickItem>
#include <QtWaylandCompositor/QWaylandSurface>
#include <algorithm>
#include <cstring>
#include <wayland-server-core.h>

namespace {

const QString kLetters = QStringLiteral("letters");
const QString kNumbers = QStringLiteral("numbers");
const QString kSymbols = QStringLiteral("symbols");
const QString kEmoji = QStringLiteral("emoji");
const QString kPhone2 = QStringLiteral("phone2");

const QString kChar = QStringLiteral("char");
const QString kSpace = QStringLiteral("space");
const QString kPad = QStringLiteral("pad");
const QString kShift = QStringLiteral("shift");
const QString kDelete = QStringLiteral("delete");
const QString kMode = QStringLiteral("mode");
const QString kSymbolsKey = QStringLiteral("symbols");
const QString kReturn = QStringLiteral("return");
const QString kPhoneSwitch = QStringLiteral("phoneSwitch");
const QString kNone = QStringLiteral("none");

bool isBoundary(const QString &t)
{
    static const QString b = QStringLiteral(".,;:!?");
    return t == QLatin1String(" ") || (t.size() == 1 && b.contains(t.at(0)));
}

bool isWordChar(QChar c)
{
    return c.isLetterOrNumber() || c == QLatin1Char('\'') || c == QChar(0x2019);
}

QString quoted(const QString &w)
{
    return QChar(0x201C) + w + QChar(0x201D);
}

bool isQuoted(const QString &s)
{
    return s.size() >= 2 && s.front() == QChar(0x201C) && s.back() == QChar(0x201D);
}

QString unquoted(const QString &s)
{
    return isQuoted(s) ? s.mid(1, s.size() - 2) : s;
}

QString upper(const QString &s)
{
    const QString u = s.toUpper();
    return u.size() == s.size() ? u : s;
}

} // namespace

KeyboardEngine::KeyboardEngine(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    m_holdTimer.setSingleShot(true);
    connect(&m_holdTimer, &QTimer::timeout, this, [this] {
        Touch *t = touch(m_holdTouch);
        if (!t || t->consumed || t->kind != TouchKind::Key || t->key < 0 || t->key >= m_keys.size())
            return;
        const Key &k = m_keys.at(t->key);
        if (k.type == kSpace) {
            enterTrackpad(t->id);
        } else if (m_type == QLatin1String("phonePad") && k.text == QLatin1String("0")) {
            // Long-press 0 on the phone pad dials "+".
            t->consumed = true;
            insertText(QStringLiteral("+"));
            emit haptic(QStringLiteral("selection"));
            emitPressed();
        } else if (!k.alternates.isEmpty()) {
            showAlternates(t->id);
        }
    });
    connect(&m_deleteTimer, &QTimer::timeout, this, &KeyboardEngine::onDeleteTimer);
    m_contextTimer.setSingleShot(true);
    m_contextTimer.setInterval(0);
    connect(&m_contextTimer, &QTimer::timeout, this, &KeyboardEngine::flushContext);
    m_resyncTimer.setSingleShot(true);
    m_resyncTimer.setInterval(kResyncMs);
    connect(&m_resyncTimer, &QTimer::timeout, this, &KeyboardEngine::resyncContext);
    m_candidateTimer.setSingleShot(true);
    m_candidateTimer.setInterval(kCandidateDelayMs);
    connect(&m_candidateTimer, &QTimer::timeout, this, &KeyboardEngine::flushCandidates);
    m_dictionaryTimer.setSingleShot(true);
    connect(&m_dictionaryTimer, &QTimer::timeout, this, &KeyboardEngine::startDictionaryJob);
    scheduleDictionary();
    m_dictation = new KbDictation(this);
    connect(m_dictation, &KbDictation::textReady, this, &KeyboardEngine::commitDictation);
    connect(m_dictation, &KbDictation::feedback, this, [this](const QString &kind) {
        if (kind == QLatin1String("error")) // the press itself already gave the selection tick
            emit haptic(kind);
    });
    loadLayout();
    buildLayout();
    updateAutoCap();
}

KeyboardEngine::~KeyboardEngine() = default;

// ------------------------------------------------------------------ configuration

void KeyboardEngine::setWidth(qreal w)
{
    if (qFuzzyCompare(w, m_width) || w <= 0)
        return;
    m_width = w;
    buildLayout();
    emit layoutChanged();
}

void KeyboardEngine::setHints(int h)
{
    if (h == m_hints)
        return;
    m_hints = h;
    emit hintsChanged();
    emit returnKeyChanged();
    reset();
}

void KeyboardEngine::setEnterKeyType(int t)
{
    if (t == m_enterKeyType)
        return;
    m_enterKeyType = t;
    emit returnKeyChanged();
    if (typeForHints() != m_type)
        reset();
}

void KeyboardEngine::setEnterKeyLabel(const QString &l)
{
    if (l == m_enterKeyLabel)
        return;
    m_enterKeyLabel = l;
    emit returnKeyChanged();
}

void KeyboardEngine::setReturnKeyAutoEnable(int v)
{
    if (v == m_returnAutoEnable)
        return;
    m_returnAutoEnable = v;
    emit returnKeyChanged();
}

void KeyboardEngine::setReturnKeyAllowed(bool v)
{
    if (v == m_returnAllowed)
        return;
    m_returnAllowed = v;
    emit returnKeyChanged();
}

void KeyboardEngine::setSurroundingText(const QString &t)
{
    if (t == m_text)
        return;
    m_text = t;
    contextWritten();
    emit contextChanged();
    emit returnKeyChanged();
}

void KeyboardEngine::setCursorPosition(int c)
{
    if (c == m_cursor)
        return;
    m_cursor = c;
    contextWritten();
    emit contextChanged();
}

void KeyboardEngine::setAnchorPosition(int a)
{
    if (a == m_anchor)
        return;
    m_anchor = a;
    emit contextChanged();
}

void KeyboardEngine::setContextKnown(bool k)
{
    if (k == m_contextKnown)
        return;
    m_contextKnown = k;
    m_pendingEchoes.clear();
    m_contextEchoed = false;
    contextWritten();
    emit contextChanged();
    emit returnKeyChanged();
}

void KeyboardEngine::setAsynchronous(bool on)
{
    if (on == m_asynchronous)
        return;
    flush();
    m_asynchronous = on;
    emit settingsChanged();
}

// A context property was written (text, caret or "known").
void KeyboardEngine::contextWritten()
{
    if (!m_contextKnown)
        return;
    if (m_selfEdit) {
        // The owner applied our own edit inside the emit: the caller reads the context
        // when the emit returns (text and caret are both written by then).
        m_contextTouched = true;
        return;
    }
    if (m_asynchronous) {
        // Text and caret are separate writes of one update: look once, when both are in.
        m_contextDirty = true;
        m_contextTimer.start();
        return;
    }
    syncBeforeFromContext();
}

void KeyboardEngine::flushContext()
{
    if (!m_contextDirty)
        return;
    m_contextDirty = false;
    m_contextTimer.stop();
    syncBeforeFromContext();
}

void KeyboardEngine::flush()
{
    flushContext();
    flushCandidates();
}

void KeyboardEngine::syncBeforeFromContext()
{
    if (!m_contextKnown)
        return;
    const QString b = contextBefore();
    // Echoes arrive in the order of the edits: the oldest match is the one (the same text
    // may be expected twice, typed and again after a deletion).
    const qsizetype echo = m_pendingEchoes.indexOf(b);
    if (echo >= 0) {
        // The owner caught up with one of our own edits; later ones are still on their
        // way, so the text we expect stays ahead of what it reported.
        m_pendingEchoes.remove(0, echo + 1);
        m_contextEchoed = true;
        if (m_pendingEchoes.isEmpty())
            m_resyncTimer.stop();
        return;
    }
    if (b == m_before)
        return;
    if (!m_pendingEchoes.isEmpty()) {
        // Not the text after any of our edits, but edits are still on their way: this may
        // be a state from before them (an owner that rewrites what is typed) as well as a
        // real change. Taking it now would throw the newer edits away, so keep our own
        // text and look again once the owner has been quiet for a moment.
        m_resyncTimer.start();
        return;
    }
    adoptContext(b);
}

void KeyboardEngine::resyncContext()
{
    m_pendingEchoes.clear();
    if (!m_contextKnown)
        return;
    const QString b = contextBefore();
    if (b != m_before)
        adoptContext(b);
}

void KeyboardEngine::adoptContext(const QString &b)
{
    // The caret moved or the text changed under us.
    m_pendingEchoes.clear();
    m_resyncTimer.stop();
    m_before = b;
    m_lastSpaceMs = -1000;
    updateAutoCap();
    updateCandidates();
}

void KeyboardEngine::expectEcho(const QString &before)
{
    if (!m_contextKnown)
        return;
    if (!m_pendingEchoes.isEmpty() && m_pendingEchoes.constLast() == before)
        return;
    m_pendingEchoes.append(before);
    // An owner that never reports its text (a terminal) never echoes either.
    if (m_pendingEchoes.size() > kMaxPendingEchoes)
        m_pendingEchoes.removeFirst();
}

bool KeyboardEngine::surroundingDeleteSafe()
{
    return m_contextKnown && m_contextEchoed && m_pendingEchoes.isEmpty() && !m_contextDirty
        && contextBefore() == m_before;
}

namespace {
// qt_text_input_method_v1 events, in protocol order (qt-text-input-method-unstable-v1.xml).
constexpr uint32_t kQtStartInputMethodEvent = 3;   // serial, surrounding_text_offset
constexpr uint32_t kQtEndInputMethodEvent = 5;     // serial, commit, preedit, replace start, length

wl_iterator_result findQtTextInputMethod(wl_resource *resource, void *data)
{
    if (std::strcmp(wl_resource_get_class(resource), "qt_text_input_method_v1") != 0)
        return WL_ITERATOR_CONTINUE;
    *static_cast<wl_resource **>(data) = resource;
    return WL_ITERATOR_STOP;
}
} // namespace

bool KeyboardEngine::commitToQtClient(const QString &text)
{
    const auto *item = qobject_cast<QWaylandQuickItem *>(QGuiApplication::focusObject());
    const QWaylandSurface *surface = item ? item->surface() : nullptr;
    const QWaylandClient *client = surface ? surface->client() : nullptr;
    wl_client *wl = client ? client->client() : nullptr;
    if (!wl || text.isEmpty())
        return false;
    wl_resource *textInput = nullptr;
    wl_client_for_each_resource(wl, findQtTextInputMethod, &textInput);
    if (!textInput)
        return false;
    // A plain commit at the caret: no attributes, no replacement (the offset of the
    // surrounding text only matters for those). The client answers with its new state and
    // an acknowledge, which Qt's compositor takes as usual; nobody waits for it.
    const uint32_t serial = wl_display_next_serial(wl_client_get_display(wl));
    wl_resource_post_event(textInput, kQtStartInputMethodEvent, serial, 0);
    wl_resource_post_event(textInput, kQtEndInputMethodEvent, serial, text.toUtf8().constData(), "", 0, 0);
    return true;
}

QString KeyboardEngine::focusProtocol()
{
    const auto *item = qobject_cast<QWaylandQuickItem *>(QGuiApplication::focusObject());
    const QWaylandSurface *surface = item ? item->surface() : nullptr;
    const QWaylandClient *client = surface ? surface->client() : nullptr;
    if (!client)
        return QString();
    // The order in which Qt's compositor picks a protocol for input method events.
    const QWaylandClient::TextInputProtocols p = client->textInputProtocols();
    if (p.testFlag(QWaylandClient::TextInputV2))
        return QStringLiteral("v2");
    if (p.testFlag(QWaylandClient::TextInputV3))
        return QStringLiteral("v3");
    if (p.testFlag(QWaylandClient::QtTextInputMethodV1))
        return QStringLiteral("qt");
    return QString();
}

void KeyboardEngine::setLanguage(const QString &l)
{
    if (l == m_language || l.isEmpty())
        return;
    m_language = l;
    m_dictionaryLoaded = false;
    scheduleDictionary();
    loadLayout();
    buildLayout();
    emit languageChanged();
    emit layoutChanged();
    updateCandidates();
}

void KeyboardEngine::setLanguages(const QStringList &l)
{
    if (l == m_languages)
        return;
    m_languages = l;
    emit languageChanged();
    emit layoutChanged();
}

void KeyboardEngine::setSystemDictionary(bool on)
{
    if (on == m_systemDictionary)
        return;
    m_systemDictionary = on;
    m_dictionaryLoaded = false;
    scheduleDictionary();
    emit languageChanged();
}

void KeyboardEngine::setLearnedFile(const QString &f)
{
    if (f == m_learnedFile)
        return;
    m_learnedFile = f;
    emit learnedFileChanged();
    reloadLearned();
}

void KeyboardEngine::setPredictive(bool on)
{
    if (on == m_predictive)
        return;
    m_predictive = on;
    buildLayout();
    emit layoutChanged();
    updateCandidates();
}

void KeyboardEngine::setEmojiAllowed(bool on)
{
    if (on == m_emojiAllowed)
        return;
    m_emojiAllowed = on;
    emit layoutChanged();
}

void KeyboardEngine::setHomeIndicatorHeight(qreal h)
{
    if (qFuzzyCompare(h, m_homeIndicator))
        return;
    m_homeIndicator = h;
    emit layoutChanged();
}

// ------------------------------------------------------------------ layout

void KeyboardEngine::loadLayout()
{
    QFile f(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/layouts/%1.json").arg(m_language));
    if (!f.open(QIODevice::ReadOnly)) {
        f.setFileName(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/layouts/en_US.json"));
        if (!f.open(QIODevice::ReadOnly))
            return;
    }
    m_layout = QJsonDocument::fromJson(f.readAll()).object();
}

QStringList KeyboardEngine::rowChars(const QString &layer, int row) const
{
    QStringList out;
    const QJsonArray rows = m_layout.value(layer).toArray();
    for (const QJsonValue &v : rows.at(row).toArray())
        out.append(v.toString());
    return out;
}

QStringList KeyboardEngine::alternatesFor(const QString &text) const
{
    QStringList out;
    const QJsonObject alts = m_layout.value(QStringLiteral("alternates")).toObject();
    for (const QJsonValue &v : alts.value(text).toArray())
        out.append(v.toString());
    return out;
}

QString KeyboardEngine::typeForHints() const
{
    const int h = m_hints;
    if (h & Qt::ImhDigitsOnly)
        return QStringLiteral("numberPad");
    if (h & Qt::ImhFormattedNumbersOnly)
        return QStringLiteral("decimalPad");
    if (h & Qt::ImhDialableCharactersOnly)
        return QStringLiteral("phonePad");
    if (h & Qt::ImhEmailCharactersOnly)
        return QStringLiteral("email");
    if (h & Qt::ImhUrlCharactersOnly)
        return QStringLiteral("url");
    if (h & Qt::ImhPreferNumbers)
        return QStringLiteral("default");
    if (m_enterKeyType == Qt::EnterKeySearch && !(h & Qt::ImhMultiLine))
        return QStringLiteral("webSearch");
    return QStringLiteral("default");
}

bool KeyboardEngine::isPad() const
{
    return m_type.endsWith(QLatin1String("Pad"));
}

bool KeyboardEngine::secure() const
{
    return m_hints & (Qt::ImhHiddenText | Qt::ImhSensitiveData);
}

bool KeyboardEngine::barVisible() const
{
    return m_predictive && !isPad() && !secure() && !(m_hints & Qt::ImhNoPredictiveText) && m_layer != kEmoji;
}

qreal KeyboardEngine::totalHeight() const
{
    return keyAreaTop() + kKeyAreaHeight + kStripHeight;
}

bool KeyboardEngine::emojiButtonVisible() const
{
    return m_emojiAllowed && !isPad() && !secure() && m_layer != kEmoji;
}

bool KeyboardEngine::micVisible() const
{
    return !isPad() && !secure();
}

QRectF KeyboardEngine::micButtonRect() const
{
    const qreal stripTop = keyAreaTop() + kKeyAreaHeight;
    return QRectF(m_width - kStripButtonCenterX - kStripButton / 2, stripTop + kStripButtonCenterY - kStripButton / 2,
                  kStripButton, kStripButton);
}

bool KeyboardEngine::micHit(qreal x, qreal y) const
{
    if (!micVisible() || y >= totalHeight() - m_homeIndicator)
        return false;
    const QPointF c = micButtonRect().center();
    return QLineF(c, QPointF(x, y)).length() <= kStripButton / 2;
}

bool KeyboardEngine::globeVisible() const
{
    return m_languages.size() > 1 && !(m_hints & Qt::ImhLatinOnly) && !isPad() && m_layer != kEmoji;
}

bool KeyboardEngine::shiftEnabled() const
{
    return !(m_hints & (Qt::ImhUppercaseOnly | Qt::ImhLowercaseOnly));
}

void KeyboardEngine::addKey(QVector<Key> &out, const QString &id, const QString &type, const QString &text,
                            const QString &label, qreal x, qreal y, qreal w, qreal h, int row)
{
    Key k;
    k.id = id;
    k.type = type;
    k.text = text;
    k.label = label;
    k.rect = QRectF(x, y, w, h);
    k.row = row;
    if (type == kChar)
        k.alternates = alternatesFor(text);
    out.append(k);
}

void KeyboardEngine::buildLayout()
{
    QVector<Key> keys;
    const qreal W = m_width;
    const qreal top = keyAreaTop();

    if (m_layer == kEmoji) {
        // The emoji page draws its own grid; only the strip is engine-driven.
    } else if (isPad()) {
        const qreal side = 5, colGap = 12, rowGap = 7, keyH = 46, padTop = 6;
        const qreal kw = (W - 2 * side - 2 * colGap) / 3;
        auto cellX = [&](int c) { return side + c * (kw + colGap); };
        auto cellY = [&](int r) { return top + padTop + r * (keyH + rowGap); };
        const bool page2 = m_layer == kPhone2;
        static const char *digits[3][3] = { { "1", "2", "3" }, { "4", "5", "6" }, { "7", "8", "9" } };
        static const char *subs[3][3] = { { "", "ABC", "DEF" }, { "GHI", "JKL", "MNO" }, { "PQRS", "TUV", "WXYZ" } };
        static const char *dial[3][3] = { { "+", "*", "#" }, { "(", ")", "-" }, { ",", ";", "/" } };
        for (int r = 0; r < 3; ++r) {
            for (int c = 0; c < 3; ++c) {
                const QString t = QString::fromUtf8(page2 ? dial[r][c] : digits[r][c]);
                addKey(keys, t, kPad, t, t, cellX(c), cellY(r), kw, keyH, r);
                if (!page2)
                    keys.last().sub = QString::fromUtf8(subs[r][c]);
            }
        }
        if (m_type == QLatin1String("decimalPad")) {
            const QString dp = QLocale().decimalPoint();
            addKey(keys, QStringLiteral("decimal"), kPad, dp, dp, cellX(0), cellY(3), kw, keyH, 3);
        } else if (m_type == QLatin1String("phonePad")) {
            if (page2)
                addKey(keys, QStringLiteral("phoneDigits"), kPhoneSwitch, QString(), QStringLiteral("123"), cellX(0), cellY(3), kw, keyH, 3);
            else
                addKey(keys, QStringLiteral("phoneSymbols"), kPhoneSwitch, QString(), QStringLiteral("+*#"), cellX(0), cellY(3), kw, keyH, 3);
        } else {
            addKey(keys, QStringLiteral("empty"), kNone, QString(), QString(), cellX(0), cellY(3), kw, keyH, 3);
        }
        addKey(keys, QStringLiteral("0"), kPad, QStringLiteral("0"), QStringLiteral("0"), cellX(1), cellY(3), kw, keyH, 3);
        addKey(keys, QStringLiteral("delete"), kDelete, QString(), QString(), cellX(2), cellY(3), kw, keyH, 3);
    } else {
        const qreal k = (W - 2 * kSideInset - 9 * kGap) / 10;
        const qreal p = k + kGap;
        auto rowTop = [&](int r) { return top + 6 + r * kRowPitch; };
        const bool letters = m_layer == kLetters;
        const QString layerName = letters ? kLetters : m_layer;

        // Rows 1-2.
        for (int r = 0; r < 2; ++r) {
            const QStringList chars = rowChars(layerName, r);
            const qreal x0 = chars.size() == 10 ? kSideInset : (W - (chars.size() * k + (chars.size() - 1) * kGap)) / 2;
            for (int i = 0; i < chars.size(); ++i)
                addKey(keys, chars.at(i), kChar, chars.at(i), chars.at(i), x0 + i * p, rowTop(r), k, kKeyHeight, r);
        }
        // Row 3.
        const QStringList row3 = rowChars(layerName, 2);
        if (letters) {
            addKey(keys, QStringLiteral("shift"), kShift, QString(), QString(), kSideInset, rowTop(2), 42, kKeyHeight, 2);
            const qreal x0 = (W - (row3.size() * k + (row3.size() - 1) * kGap)) / 2;
            for (int i = 0; i < row3.size(); ++i)
                addKey(keys, row3.at(i), kChar, row3.at(i), row3.at(i), x0 + i * p, rowTop(2), k, kKeyHeight, 2);
            addKey(keys, QStringLiteral("delete"), kDelete, QString(), QString(), W - kSideInset - 42, rowTop(2), 42, kKeyHeight, 2);
        } else {
            addKey(keys, QStringLiteral("symbols"), kSymbolsKey, QString(),
                   m_layer == kSymbols ? QStringLiteral("123") : QStringLiteral("#+="), kSideInset, rowTop(2), 44, kKeyHeight, 2);
            const qreal pw = 48, pg = 8;
            const qreal x0 = (W - (row3.size() * pw + (row3.size() - 1) * pg)) / 2;
            for (int i = 0; i < row3.size(); ++i)
                addKey(keys, row3.at(i), kChar, row3.at(i), row3.at(i), x0 + i * (pw + pg), rowTop(2), pw, kKeyHeight, 2);
            addKey(keys, QStringLiteral("delete"), kDelete, QString(), QString(), W - kSideInset - 44, rowTop(2), 44, kKeyHeight, 2);
        }
        // Row 4.
        const qreal y4 = rowTop(3);
        addKey(keys, QStringLiteral("mode"), kMode, QString(), letters ? QStringLiteral("123") : QStringLiteral("ABC"),
               kSideInset, y4, 92, kKeyHeight, 3);
        const qreal midX = kSideInset + 92 + kGap;
        const qreal midW = W - 2 * (kSideInset + 92 + kGap);
        auto addChar = [&](const QString &id, const QString &text, qreal x, qreal w) {
            addKey(keys, id, kChar, text, text, x, y4, w, kKeyHeight, 3);
        };
        if (m_type == QLatin1String("email")) {
            const qreal sw = midW - 2 * (42 + kGap);
            addKey(keys, QStringLiteral("space"), kSpace, QStringLiteral(" "), QString(), midX, y4, sw, kKeyHeight, 3);
            addChar(QStringLiteral("at"), QStringLiteral("@"), midX + sw + kGap, 42);
            addChar(QStringLiteral("dot"), QStringLiteral("."), midX + sw + kGap + 42 + kGap, 42);
        } else if (m_type == QLatin1String("url") || m_type == QLatin1String("webSearch")) {
            // Address fields double as search boxes (the browser's): a wide space bar and ".",
            // like the web search layout. "/" is on the 123 layer.
            const qreal sw = midW - (42 + kGap);
            addKey(keys, QStringLiteral("space"), kSpace, QStringLiteral(" "), QString(), midX, y4, sw, kKeyHeight, 3);
            addChar(QStringLiteral("dot"), QStringLiteral("."), midX + sw + kGap, 42);
        } else {
            addKey(keys, QStringLiteral("space"), kSpace, QStringLiteral(" "), QString(), midX, y4, midW, kKeyHeight, 3);
        }
        addKey(keys, QStringLiteral("return"), kReturn, QString(), QString(), W - kSideInset - 92, y4, 92, kKeyHeight, 3);
    }

    computeHitRegions(keys);
    m_keys = keys;
    m_keyList.clear();
    for (int i = 0; i < m_keys.size(); ++i) {
        const Key &k = m_keys.at(i);
        QVariantMap m;
        m.insert(QStringLiteral("index"), i);
        m.insert(QStringLiteral("id"), k.id);
        m.insert(QStringLiteral("type"), k.type);
        m.insert(QStringLiteral("text"), k.text);
        m.insert(QStringLiteral("label"), k.label);
        m.insert(QStringLiteral("sub"), k.sub);
        m.insert(QStringLiteral("x"), k.rect.x());
        m.insert(QStringLiteral("y"), k.rect.y());
        m.insert(QStringLiteral("width"), k.rect.width());
        m.insert(QStringLiteral("height"), k.rect.height());
        m.insert(QStringLiteral("hitX"), k.hit.x());
        m.insert(QStringLiteral("hitY"), k.hit.y());
        m.insert(QStringLiteral("hitWidth"), k.hit.width());
        m.insert(QStringLiteral("hitHeight"), k.hit.height());
        m.insert(QStringLiteral("row"), k.row);
        m.insert(QStringLiteral("hasAlternates"), !k.alternates.isEmpty());
        // Pads draw delete without a key cap (only while pressed).
        m.insert(QStringLiteral("cap"), !(isPad() && k.type == kDelete) && k.type != kNone);
        m_keyList.append(m);
    }

    // Keep active touches pointing at the key under them (the layer may have changed).
    for (auto it = m_touches.begin(); it != m_touches.end(); ++it) {
        if (it->kind != TouchKind::Key)
            continue;
        const int k = keyAt(it->last.x(), it->last.y());
        it->key = k;
        it->startKey = keyAt(it->start.x(), it->start.y());
        if (k < 0)
            it->kind = TouchKind::Dead;
    }
}

void KeyboardEngine::computeHitRegions(QVector<Key> &keys) const
{
    const qreal top = keyAreaTop();
    const qreal bottom = top + kKeyAreaHeight;
    int maxRow = -1;
    for (const Key &k : keys)
        maxRow = std::max(maxRow, k.row);
    // Row bands: halfway between rows; the first and last rows reach the key area edges.
    QVector<qreal> rowTopY(maxRow + 1, 0), rowBottomY(maxRow + 1, 0);
    for (int r = 0; r <= maxRow; ++r) {
        for (const Key &k : keys) {
            if (k.row == r) {
                rowTopY[r] = k.rect.top();
                rowBottomY[r] = k.rect.bottom();
                break;
            }
        }
    }
    for (int r = 0; r <= maxRow; ++r) {
        const qreal y0 = r == 0 ? top : (rowBottomY[r - 1] + rowTopY[r]) / 2;
        const qreal y1 = r == maxRow ? bottom : (rowBottomY[r] + rowTopY[r + 1]) / 2;
        QVector<int> idx;
        for (int i = 0; i < keys.size(); ++i)
            if (keys.at(i).row == r)
                idx.append(i);
        std::sort(idx.begin(), idx.end(), [&](int a, int b) { return keys.at(a).rect.x() < keys.at(b).rect.x(); });
        for (int j = 0; j < idx.size(); ++j) {
            Key &k = keys[idx.at(j)];
            const qreal x0 = j == 0 ? 0 : (keys.at(idx.at(j - 1)).rect.right() + k.rect.left()) / 2;
            const qreal x1 = j == idx.size() - 1 ? m_width : (k.rect.right() + keys.at(idx.at(j + 1)).rect.left()) / 2;
            k.hit = QRectF(x0, y0, x1 - x0, y1 - y0);
        }
    }
}

int KeyboardEngine::keyAt(qreal x, qreal y) const
{
    for (int i = 0; i < m_keys.size(); ++i) {
        const QRectF &h = m_keys.at(i).hit;
        const bool lastCol = qFuzzyCompare(h.right(), m_width);
        const bool lastRow = qFuzzyCompare(h.bottom(), keyAreaTop() + kKeyAreaHeight);
        if (x >= h.left() && (x < h.right() || (lastCol && x <= h.right()))
            && y >= h.top() && (y < h.bottom() || (lastRow && y <= h.bottom())))
            return m_keys.at(i).type == kNone ? -1 : i;
    }
    return -1;
}

int KeyboardEngine::keyIndex(const QString &id) const
{
    for (int i = 0; i < m_keys.size(); ++i)
        if (m_keys.at(i).id == id)
            return i;
    return -1;
}

QRectF KeyboardEngine::keyRect(const QString &id) const
{
    const int i = keyIndex(id);
    return i < 0 ? QRectF() : m_keys.at(i).rect;
}

QString KeyboardEngine::regionAt(qreal x, qreal y) const
{
    if (x < 0 || x > m_width)
        return QStringLiteral("none");
    const qreal keysTop = keyAreaTop();
    const qreal stripTop = keysTop + kKeyAreaHeight;
    if (m_layer == kEmoji) {
        if (y >= stripTop && y < totalHeight() - m_homeIndicator)
            return QStringLiteral("strip");
        return QStringLiteral("none");
    }
    if (barVisible() && y >= 0 && y < keysTop)
        return QStringLiteral("bar");
    if (y >= keysTop && y <= stripTop)
        return QStringLiteral("keys");
    if (y > stripTop && y < totalHeight() - m_homeIndicator)
        return QStringLiteral("strip");
    return QStringLiteral("none");
}

QString KeyboardEngine::stripButtonAt(qreal x, qreal y) const
{
    if (regionAt(x, y) != QLatin1String("strip"))
        return QString();
    // Each button owns the strip from its screen edge to kStripButtonReach past its
    // centre (never more than half the width, for very narrow panels).
    const qreal reach = qMin(kStripButtonCenterX + kStripButtonReach, m_width / 2);
    if (x < reach && (emojiButtonVisible() || globeVisible()))
        return QStringLiteral("left");
    if (x >= m_width - reach && !isPad())
        return QStringLiteral("right");
    return QString();
}

// ------------------------------------------------------------------ state readers

QString KeyboardEngine::shiftState() const
{
    switch (m_shift) {
    case ShiftOn: return QStringLiteral("shifted");
    case CapsLock: return QStringLiteral("capsLock");
    default: return QStringLiteral("off");
    }
}

QString KeyboardEngine::returnLabel() const
{
    if (m_hints & Qt::ImhMultiLine)
        return QString();
    if (!m_enterKeyLabel.isEmpty())
        return m_enterKeyLabel;
    switch (m_enterKeyType) {
    case Qt::EnterKeyDone: return QStringLiteral("Done");
    case Qt::EnterKeyGo: return QStringLiteral("Go");
    case Qt::EnterKeySearch: return QStringLiteral("Search");
    case Qt::EnterKeySend: return QStringLiteral("Send");
    case Qt::EnterKeyNext: return QStringLiteral("Next");
    case Qt::EnterKeyPrevious: return QStringLiteral("Prev");
    default: return QString();
    }
}

bool KeyboardEngine::returnAction() const
{
    if (m_hints & Qt::ImhMultiLine)
        return false;
    static const QStringList actionLabels { QStringLiteral("Join"), QStringLiteral("Route"), QStringLiteral("Continue") };
    if (!m_enterKeyLabel.isEmpty() && actionLabels.contains(m_enterKeyLabel))
        return true;
    switch (m_enterKeyType) {
    case Qt::EnterKeyDone:
    case Qt::EnterKeyGo:
    case Qt::EnterKeySearch:
    case Qt::EnterKeySend:
        return true;
    default:
        return false;
    }
}

bool KeyboardEngine::returnEnabled() const
{
    if (!m_returnAllowed)
        return false;
    const bool autoEnable = m_returnAutoEnable == 1
        || (m_returnAutoEnable < 0 && (m_enterKeyType == Qt::EnterKeySearch || m_enterKeyType == Qt::EnterKeySend));
    return !(autoEnable && m_contextKnown && m_text.isEmpty());
}

QVariantList KeyboardEngine::pressedKeys() const
{
    QVariantList out;
    for (const Touch &t : m_touches) {
        if (t.kind != TouchKind::Key || t.consumed || t.cancelled || t.key < 0)
            continue;
        if (t.id == m_trackpadTouch)
            continue;
        out.append(t.key);
    }
    return out;
}

bool KeyboardEngine::stripLeftPressed() const
{
    for (const Touch &t : m_touches)
        if (t.kind == TouchKind::StripLeft)
            return true;
    return false;
}

bool KeyboardEngine::stripRightPressed() const
{
    for (const Touch &t : m_touches)
        if (t.kind == TouchKind::StripRight)
            return true;
    return false;
}

int KeyboardEngine::pressedCandidate() const
{
    for (const Touch &t : m_touches)
        if (t.kind == TouchKind::Bar && !t.cancelled)
            return t.slot;
    return -1;
}

QString KeyboardEngine::keyText(int index) const
{
    if (index < 0 || index >= m_keys.size())
        return QString();
    const Key &k = m_keys.at(index);
    if (k.type == kChar && lettersLayer() && m_shift != ShiftOff)
        return upper(k.text);
    return k.text;
}

bool KeyboardEngine::isCharKey(int index) const
{
    if (index < 0 || index >= m_keys.size())
        return false;
    const QString &t = m_keys.at(index).type;
    return t == kChar || t == kSpace || t == kPad;
}

QString KeyboardEngine::previewText() const
{
    return keyText(m_previewKey);
}

QString KeyboardEngine::currentWord() const
{
    int i = int(m_before.size());
    while (i > 0 && isWordChar(m_before.at(i - 1)))
        --i;
    while (i < m_before.size() && !m_before.at(i).isLetterOrNumber())
        ++i;
    return m_before.mid(i);
}

// ------------------------------------------------------------------ touches

KeyboardEngine::Touch *KeyboardEngine::touch(int id)
{
    auto it = m_touches.find(id);
    return it == m_touches.end() ? nullptr : &it.value();
}

void KeyboardEngine::touchDown(int id, qreal x, qreal y)
{
    flushContext();
    const qint64 t = now();
    const QPointF p(x, y);
    if (m_touches.contains(id))
        endTouch(id);
    Touch tc;
    tc.id = id;
    tc.start = tc.last = p;
    tc.lastMs = t;

    // Ghost-touch guard: a second down at the same spot within a few ms is a digitizer echo.
    const bool ghost = t - m_lastDownMs < kGhostMs && QLineF(p, m_lastDownPos).length() <= kGhostDistance;
    m_lastDownMs = t;
    m_lastDownPos = p;
    if (ghost || m_altKey >= 0) {
        m_touches.insert(id, tc);
        return;
    }
    if (trackpadActive()) {
        // A second finger toggles "extend selection" while the trackpad runs.
        m_trackpadExtend = !m_trackpadExtend;
        m_trackpadAccum = QPointF();
        emit haptic(QStringLiteral("selection"));
        emit trackpadChanged();
        m_touches.insert(id, tc);
        return;
    }

    const QString region = regionAt(x, y);
    if (region == QLatin1String("bar")) {
        tc.kind = TouchKind::Bar;
        tc.slot = qBound(0, int(x / (m_width / 3)), 2);
        m_touches.insert(id, tc);
        emitPressed();
        return;
    }
    if (region == QLatin1String("strip")) {
        const QString button = stripButtonAt(x, y);
        if (button == QLatin1String("left"))
            tc.kind = TouchKind::StripLeft;
        else if (micHit(x, y))   // the microphone: its drawn circle only
            tc.kind = TouchKind::StripRight;
        m_touches.insert(id, tc);
        if (tc.kind != TouchKind::Dead) {
            emit keySound(QStringLiteral("modifier"));
            emit haptic(QStringLiteral("selection"));
            emitPressed();
        }
        return;
    }
    const int k = region == QLatin1String("keys") ? keyAt(x, y) : -1;
    if (k < 0) {
        m_touches.insert(id, tc);
        return;
    }

    // Rollover: a new finger commits the keys still held by other fingers, in touch-down order.
    for (int other : std::as_const(m_touchOrder)) {
        Touch *o = touch(other);
        if (!o || o->kind != TouchKind::Key || o->consumed || o->cancelled || o->id == m_altTouch)
            continue;
        if (!isCharKey(o->key))
            continue;
        o->consumed = true;
        if (m_holdTouch == o->id)
            m_holdTimer.stop();
        commitKey(o->key, o);
    }

    tc.kind = TouchKind::Key;
    tc.key = tc.startKey = k;
    m_touches.insert(id, tc);
    m_touchOrder.append(id);
    Touch &cur = m_touches[id];
    const Key &key = m_keys.at(k);
    if (key.type == kChar || key.type == kPad) {
        setPreview(key.type == kChar ? k : -1);
        m_previewTouch = id;
        emit keySound(QStringLiteral("letter"));
        emit haptic(QStringLiteral("selection"));
        const bool phoneZero = m_type == QLatin1String("phonePad") && key.text == QLatin1String("0");
        if (!key.alternates.isEmpty() || phoneZero) {
            m_holdTouch = id;
            m_holdTimer.start(kAlternatesHoldMs);
        }
    } else if (key.type == kSpace) {
        setPreview(-1);
        emit keySound(QStringLiteral("letter"));
        emit haptic(QStringLiteral("selection"));
        cur.holdArmed = true;
        m_holdTouch = id;
        m_holdTimer.start(kSpaceHoldMs);
    } else {
        setPreview(-1);
        handleFunctionDown(cur);
    }
    emitPressed();
}

void KeyboardEngine::handleFunctionDown(Touch &t)
{
    const Key key = m_keys.at(t.key);
    if (key.type == kShift) {
        if (!shiftEnabled())
            return;
        emit keySound(QStringLiteral("modifier"));
        emit haptic(QStringLiteral("selection"));
        m_shiftHeldTouch = t.id;
        shiftTapped();
    } else if (key.type == kMode) {
        emit keySound(QStringLiteral("modifier"));
        emit haptic(QStringLiteral("selection"));
        if (lettersLayer()) {
            m_autoReturn = !(m_hints & Qt::ImhPreferNumbers);
            setLayer(kNumbers);
        } else {
            m_autoReturn = false;
            setLayer(kLetters);
        }
    } else if (key.type == kSymbolsKey) {
        emit keySound(QStringLiteral("modifier"));
        emit haptic(QStringLiteral("selection"));
        setLayer(m_layer == kSymbols ? kNumbers : kSymbols);
    } else if (key.type == kPhoneSwitch) {
        emit keySound(QStringLiteral("modifier"));
        emit haptic(QStringLiteral("selection"));
        setLayer(m_layer == kPhone2 ? kLetters : kPhone2);
    } else if (key.type == kDelete) {
        m_deleteTouch = t.id;
        deletePressed();
    } else if (key.type == kReturn) {
        if (returnEnabled()) {
            emit keySound(QStringLiteral("modifier"));
            emit haptic(QStringLiteral("selection"));
        }
    }
}

void KeyboardEngine::touchMove(int id, qreal x, qreal y)
{
    Touch *t = touch(id);
    if (!t || t->kind == TouchKind::Dead || t->consumed)
        return;
    const QPointF p(x, y);
    const qint64 ms = now();
    if (id == m_trackpadTouch) {
        moveTrackpad(*t, p, ms);
        t->last = p;
        t->lastMs = ms;
        return;
    }
    if (id == m_altTouch) {
        updateAlternatesHighlight(p);
        t->last = p;
        t->lastMs = ms;
        return;
    }
    bool changed = false;
    if (t->kind == TouchKind::Bar) {
        const bool inside = regionAt(x, y) == QLatin1String("bar") && qBound(0, int(x / (m_width / 3)), 2) == t->slot;
        if (!inside && !t->cancelled) {
            t->cancelled = true;
            changed = true;
        }
    } else if (t->kind == TouchKind::Key && t->key >= 0 && t->key < m_keys.size()) {
        const QString type = m_keys.at(t->key).type;
        if (isCharKey(t->key)) {
            if (t->holdArmed && QLineF(p, t->start).length() > kSpaceHoldSlop) {
                t->holdArmed = false;
                if (m_holdTouch == id)
                    m_holdTimer.stop();
            }
            const int k = regionAt(x, y) == QLatin1String("keys") ? keyAt(x, y) : -1;
            const bool sameKind = k >= 0 && (m_keys.at(k).type == kPad) == (type == kPad);
            if (k >= 0 && k != t->key && isCharKey(k) && sameKind && m_keys.at(k).type != kSpace) {
                t->key = k;
                changed = true;
                if (m_previewTouch == id)
                    setPreview(m_keys.at(k).type == kChar ? k : -1);
                // The long-press timer restarts on the new key.
                if (m_holdTouch == id)
                    m_holdTimer.stop();
                if (!m_keys.at(k).alternates.isEmpty()) {
                    m_holdTouch = id;
                    m_holdTimer.start(kAlternatesHoldMs);
                }
            }
        } else if (type == kShift || type == kMode || type == kSymbolsKey) {
            // Slide gesture: press shift / 123 / #+=, slide onto a character, lift.
            const int k = regionAt(x, y) == QLatin1String("keys") ? keyAt(x, y) : -1;
            if (k >= 0 && k != t->startKey && m_keys.at(k).type == kChar) {
                t->fromSlide = true;
                t->slideFrom = type;
                t->key = k;
                m_previewTouch = id;
                setPreview(k);
                if (type == kShift && m_shiftHeldTouch == id)
                    m_shiftHeldTouch = -1;
                changed = true;
            }
        } else if (type == kDelete || type == kReturn) {
            const QRectF r = m_keys.at(t->key).hit.adjusted(-kFunctionSlop, -kFunctionSlop, kFunctionSlop, kFunctionSlop);
            if (!t->cancelled && !r.contains(p)) {
                t->cancelled = true;
                changed = true;
                if (type == kDelete && m_deleteTouch == id) {
                    m_deleteTouch = -1;
                    deleteReleased();
                }
            }
        }
    }
    t->last = p;
    t->lastMs = ms;
    if (changed)
        emitPressed();
}

void KeyboardEngine::touchUp(int id, qreal x, qreal y)
{
    flushContext();
    touchMove(id, x, y);
    Touch *t = touch(id);
    if (!t)
        return;
    if (t->kind == TouchKind::Dead || t->consumed) {
        if (id == m_shiftHeldTouch)
            m_shiftHeldTouch = -1;
        endTouch(id);
        return;
    }
    if (id == m_trackpadTouch) {
        exitTrackpad();
        endTouch(id);
        return;
    }
    if (id == m_altTouch) {
        const QString text = m_altIndex >= 0 && m_altIndex < m_altTexts.size() ? m_altTexts.at(m_altIndex) : QString();
        hideAlternates();
        endTouch(id);
        if (!text.isEmpty())
            insertText(text);
        return;
    }
    const bool above = y < -kCancelAbove;
    const Touch tc = *t;
    endTouch(id);
    switch (tc.kind) {
    case TouchKind::Bar:
        if (!tc.cancelled)
            tapCandidate(tc.slot);
        break;
    case TouchKind::StripLeft:
        if (stripButtonAt(x, y) == QLatin1String("left")) {
            if (globeVisible())
                nextLanguage();
            else if (emojiButtonVisible())
                setLayer(kEmoji);
        }
        break;
    case TouchKind::StripRight:
        // Only a touch that starts and ends on the microphone itself.
        if (micHit(x, y))
            m_dictation->toggle();
        break;
    case TouchKind::Key: {
        if (tc.key < 0 || tc.key >= m_keys.size())
            break;
        const QString type = m_keys.at(tc.key).type;
        if (isCharKey(tc.key)) {
            if (above)
                break;
            Touch copy = tc;
            commitKey(tc.key, &copy);
            if (tc.fromSlide) {
                if (tc.slideFrom == kShift)
                    setShift(ShiftOff);
                else if (tc.slideFrom == kMode && !(m_hints & Qt::ImhPreferNumbers))
                    setLayer(kLetters);
                else if (tc.slideFrom == kSymbolsKey)
                    setLayer(m_layer == kSymbols ? kNumbers : kSymbols);
                updateAutoCap();
            }
        } else if (type == kShift) {
            if (m_shiftHeldTouch == id)
                m_shiftHeldTouch = -1;
            // Letters typed while shift was held: back to off (then auto-cap may apply).
            // A plain tap keeps whatever the tap chose, even against auto-capitalisation.
            if (tc.lettersTyped) {
                setShift(ShiftOff);
                updateAutoCap();
            }
        } else if (type == kReturn) {
            if (!tc.cancelled && !above && returnEnabled())
                doReturn();
        } else if (type == kDelete) {
            if (m_deleteTouch == id) {
                m_deleteTouch = -1;
                deleteReleased();
            }
        }
        break;
    }
    case TouchKind::Dead:
        break;
    }
    emitPressed();
}

void KeyboardEngine::touchCancel(int id)
{
    if (id == m_trackpadTouch)
        exitTrackpad();
    if (id == m_altTouch)
        hideAlternates();
    if (id == m_deleteTouch) {
        m_deleteTouch = -1;
        deleteReleased();
    }
    if (id == m_shiftHeldTouch)
        m_shiftHeldTouch = -1;
    endTouch(id);
    emitPressed();
}

void KeyboardEngine::endTouch(int id)
{
    m_touches.remove(id);
    m_touchOrder.removeAll(id);
    if (m_holdTouch == id) {
        m_holdTimer.stop();
        m_holdTouch = -1;
    }
    if (m_previewTouch == id) {
        m_previewTouch = -1;
        setPreview(-1);
    }
}

void KeyboardEngine::cancelAll()
{
    const QList<int> ids = m_touches.keys();
    for (int id : ids)
        touchCancel(id);
    m_touches.clear();
    m_touchOrder.clear();
    m_holdTimer.stop();
    m_deleteTimer.stop();
    m_deleteTouch = -1;
    m_shiftHeldTouch = -1;
    hideAlternates();
    if (trackpadActive())
        exitTrackpad();
    setPreview(-1);
    m_dictation->cancel();
    emitPressed();
}

void KeyboardEngine::emitPressed()
{
    emit pressedChanged();
}

void KeyboardEngine::setPreview(int key)
{
    if (key == m_previewKey)
        return;
    m_previewKey = key;
    emit previewChanged();
}

// ------------------------------------------------------------------ text

void KeyboardEngine::commitKey(int index, Touch *t)
{
    Q_UNUSED(t);
    if (index < 0 || index >= m_keys.size())
        return;
    const Key &k = m_keys.at(index);
    if (k.type == kSpace) {
        insertText(QStringLiteral(" "), true);
        return;
    }
    const QString text = keyText(index);
    if (m_shiftHeldTouch >= 0 && lettersLayer()) {
        if (Touch *s = touch(m_shiftHeldTouch))
            s->lettersTyped = true;
    }
    insertText(text);
}

void KeyboardEngine::typeText(const QString &text)
{
    flushContext();
    for (qsizetype i = 0; i < text.size(); ++i) {
        const QChar c = text.at(i);
        if (c == QLatin1Char('\n')) {
            doReturn();
        } else if (c == QLatin1Char('\b')) {
            deletePressed();    // one tap on the delete key
            deleteReleased();
        } else if (c.isHighSurrogate() && i + 1 < text.size() && text.at(i + 1).isLowSurrogate()) {
            insertText(text.mid(i, 2));     // one character outside the BMP (emoji)
            ++i;
        } else {
            insertText(QString(c), c == QLatin1Char(' '));
        }
    }
}

void KeyboardEngine::commitEmoji(const QString &emoji)
{
    if (emoji.isEmpty())
        return;
    flushContext();
    emit keySound(QStringLiteral("letter"));
    insertText(emoji);
    emit emojiUsed(emoji);
}

void KeyboardEngine::commitDictation(const QString &textIn)
{
    QString text = textIn.trimmed();
    if (text.isEmpty())
        return;
    flushContext();
    flushCandidates();
    const QString b = before();
    if (!b.isEmpty() && !b.back().isSpace() && text.front().isLetterOrNumber())
        text.prepend(QLatin1Char(' '));
    if (m_shift != ShiftOff) {
        for (qsizetype i = 0; i < text.size(); ++i) {
            if (text.at(i).isLetter()) {
                text[i] = text.at(i).toUpper();
                break;
            }
        }
    }
    m_correctionOriginal.clear();
    m_correctionApplied.clear();
    m_correctionBoundary.clear();
    m_correctionReopened = false;
    m_lastSpaceMs = -1000;
    outCommit(text);
    if (m_shift == ShiftOn && m_shiftHeldTouch < 0)
        setShift(ShiftOff);
    updateAutoCap();
    updateCandidates();
}

void KeyboardEngine::insertText(const QString &textIn, bool fromSpace)
{
    QString text = textIn;
    const QString wordBefore = currentWord();
    const bool boundary = isBoundary(text);
    // A boundary may apply the highlighted correction: it must be the one for this word.
    if (boundary)
        flushCandidates();
    bool corrected = false;
    if (boundary && autoCorrectAllowed() && m_highlighted == 1 && !m_candidates.value(1).isEmpty()
        && !isQuoted(m_candidates.value(1)) && !currentWord().isEmpty()) {
        applyAutoCorrection();
        m_correctionBoundary = text;
        corrected = true;
    }
    if (!corrected) {
        m_correctionOriginal.clear();
        m_correctionApplied.clear();
        m_correctionBoundary.clear();
        m_correctionReopened = false;
    }

    if (fromSpace && !corrected && doubleSpaceAllowed() && now() - m_lastSpaceMs <= kDoubleSpaceMs
        && m_before.size() >= 2 && m_before.endsWith(QLatin1Char(' ')) && m_before.at(m_before.size() - 2).isLetterOrNumber()) {
        outDelete(1, 1);
        text = QStringLiteral(". ");
        m_lastSpaceMs = -1000;
    } else {
        m_lastSpaceMs = fromSpace ? now() : -1000;
    }

    // Smart punctuation: "--" becomes an em dash (keyboard.smartPunctuation, off in secure fields).
    if (m_smartPunctuation && !secure() && !isPad() && text == QLatin1String("-") && m_before.endsWith(QLatin1Char('-'))
        && m_type != QLatin1String("email") && m_type != QLatin1String("url")) {
        outDelete(1, 1);
        text = QString(QChar(0x2014));
    }

    outCommit(text);

    // Next-word model (only when learning is allowed: never in mock / ephemeral sessions).
    if (fromSpace && !m_learnedFile.isEmpty() && !secure() && !wordBefore.isEmpty()) {
        const QString b = m_before.left(m_before.size() - text.size() - wordBefore.size());
        int i = int(b.size());
        while (i > 0 && b.at(i - 1).isSpace())
            --i;
        int j = i;
        while (j > 0 && isWordChar(b.at(j - 1)))
            --j;
        if (j < i)
            m_predictor.learnBigram(b.mid(j, i - j), wordBefore);
    }

    // Shift: one-shot is consumed (unless the shift key is still held).
    if (m_shift == ShiftOn && m_shiftHeldTouch < 0)
        setShift(ShiftOff);
    // Auto-return to letters after space / apostrophe on a "123"-switched layer.
    if (m_autoReturn && (m_layer == kNumbers || m_layer == kSymbols)
        && (fromSpace || text == QLatin1String("'"))) {
        m_autoReturn = false;
        setLayer(kLetters);
    }
    updateAutoCap();
    updateCandidates();
}

void KeyboardEngine::applyAutoCorrection()
{
    const QString word = currentWord();
    const QString corr = m_candidates.value(1);
    if (word.isEmpty() || corr.isEmpty())
        return;
    outDelete(int(word.size()), int(word.size()));
    outCommit(corr);
    m_correctionOriginal = word;
    m_correctionApplied = corr;
    m_correctionReopened = false;
}

void KeyboardEngine::doReturn()
{
    flushCandidates();
    if (autoCorrectAllowed() && m_highlighted == 1 && !m_candidates.value(1).isEmpty() && !currentWord().isEmpty()) {
        applyAutoCorrection();
        m_correctionBoundary = QStringLiteral("\n");
    } else {
        m_correctionOriginal.clear();
        m_correctionReopened = false;
    }
    const bool multi = m_hints & Qt::ImhMultiLine;
    const QString expected = m_before + (multi ? QStringLiteral("\n") : QString());
    m_contextTouched = false;
    m_selfEdit = true;
    emit keyAction(Qt::Key_Return, 0);
    m_selfEdit = false;
    if (m_contextKnown && m_contextTouched) {
        m_before = contextBefore();
        m_pendingEchoes.clear();
        m_contextEchoed = true;
    } else {
        m_before = expected;
        if (multi)
            expectEcho(expected);
    }
    m_lastSpaceMs = -1000;
    if (m_autoReturn && (m_layer == kNumbers || m_layer == kSymbols)) {
        m_autoReturn = false;
        setLayer(kLetters);
    }
    if (m_shift == ShiftOn && m_shiftHeldTouch < 0)
        setShift(ShiftOff);
    updateAutoCap();
    updateCandidates();
}

void KeyboardEngine::deletePressed()
{
    flushContext();
    emit keySound(QStringLiteral("delete"));
    emit haptic(QStringLiteral("selection"));
    m_deleteHeld.start();
    deleteOnce(false);
    m_deleteTimer.start(kDeleteFirstRepeatMs);
    emitPressed();
}

void KeyboardEngine::deleteReleased()
{
    m_deleteTimer.stop();
    emitPressed();
}

void KeyboardEngine::onDeleteTimer()
{
    flushContext();
    const bool words = m_deleteHeld.elapsed() >= kDeleteWordAfterMs;
    deleteOnce(words);
    m_deleteTimer.setInterval(words ? kDeleteWordRepeatMs : kDeleteRepeatMs);
}

void KeyboardEngine::deleteOnce(bool word)
{
    // Right after an auto-correction: remove the space and re-open the word (the bar offers
    // the original spelling).
    if (!word && !m_correctionOriginal.isEmpty() && !m_correctionReopened && m_correctionBoundary == QLatin1String(" ")
        && m_before.endsWith(m_correctionApplied + m_correctionBoundary)) {
        outDelete(1, 1);
        m_correctionReopened = true;
        m_lastSpaceMs = -1000;
        updateAutoCap();
        updateCandidates();
        return;
    }
    m_correctionOriginal.clear();
    m_correctionApplied.clear();
    m_correctionBoundary.clear();
    m_correctionReopened = false;

    const bool hasSelection = m_contextKnown && m_cursor != m_anchor;
    if (hasSelection || m_before.isEmpty()) {
        outDelete(0, 1);
    } else if (word) {
        static const QRegularExpression re(QStringLiteral("\\S*\\s*$"));
        const auto m = re.match(m_before);
        int n = m.hasMatch() ? int(m.capturedLength()) : 1;
        if (n <= 0)
            n = 1;
        // Key presses for clients without surrounding text: one per grapheme.
        QTextBoundaryFinder bf(QTextBoundaryFinder::Grapheme, m_before.right(n));
        int presses = 0;
        bf.toStart();
        while (bf.toNextBoundary() >= 0)
            ++presses;
        outDelete(n, std::max(1, presses));
    } else {
        QTextBoundaryFinder bf(QTextBoundaryFinder::Grapheme, m_before);
        bf.toEnd();
        const int prev = int(bf.toPreviousBoundary());
        const int n = prev >= 0 ? int(m_before.size()) - prev : 1;
        outDelete(n, 1);
    }
    m_lastSpaceMs = -1000;
    updateAutoCap();
    updateCandidates();
}

// ------------------------------------------------------------------ shift / auto-cap

void KeyboardEngine::setShift(Shift s, bool automatic)
{
    const bool autoFlag = automatic && s == ShiftOn;
    if (s == m_shift && autoFlag == m_shiftAuto)
        return;
    const bool changed = s != m_shift;
    m_shift = s;
    m_shiftAuto = autoFlag;
    if (changed)
        emit shiftStateChanged();
}

void KeyboardEngine::shiftTapped()
{
    const qint64 t = now();
    if (m_shift != CapsLock && m_capsLockEnabled && t - m_lastShiftDownMs <= kDoubleShiftMs) {
        setShift(CapsLock);
        emit haptic(QStringLiteral("selection"));
        m_lastShiftDownMs = -1000;
        return;
    }
    switch (m_shift) {
    case ShiftOff: setShift(ShiftOn); break;
    case ShiftOn: setShift(ShiftOff); break;
    case CapsLock: setShift(ShiftOff); break;
    }
    m_lastShiftDownMs = t;
}

bool KeyboardEngine::autoCapAllowed() const
{
    return m_autoCap && !(m_hints & (Qt::ImhNoAutoUppercase | Qt::ImhLowercaseOnly)) && !secure() && !isPad()
        && m_type != QLatin1String("email") && m_type != QLatin1String("url");
}

bool KeyboardEngine::autoCorrectAllowed() const
{
    return m_autoCorrect && barVisible() && m_type != QLatin1String("email") && m_type != QLatin1String("url");
}

bool KeyboardEngine::doubleSpaceAllowed() const
{
    return m_periodShortcut && !secure() && !isPad() && m_type != QLatin1String("email") && m_type != QLatin1String("url");
}

void KeyboardEngine::updateAutoCap()
{
    if (m_hints & Qt::ImhUppercaseOnly) {
        setShift(CapsLock);
        return;
    }
    if (!shiftEnabled()) {
        setShift(ShiftOff);
        return;
    }
    if (m_shift == CapsLock || (m_shift == ShiftOn && !m_shiftAuto) || m_shiftHeldTouch >= 0)
        return;
    bool want = false;
    if (autoCapAllowed()) {
        static const QRegularExpression sentence(QStringLiteral("[.!?][\"')\\]’”»]*\\s+$"));
        if (m_before.isEmpty() || m_before.endsWith(QLatin1Char('\n')) || sentence.match(m_before).hasMatch())
            want = true;
        else if ((m_hints & Qt::ImhPreferUppercase) && m_before.back().isSpace())
            want = true;
    }
    if (want && m_shift == ShiftOff)
        setShift(ShiftOn, true);
    else if (!want && m_shift == ShiftOn && m_shiftAuto)
        setShift(ShiftOff);
}

// ------------------------------------------------------------------ layers / reset

void KeyboardEngine::setLayer(const QString &l)
{
    if (l == m_layer)
        return;
    const bool barBefore = barVisible();
    m_holdTimer.stop();
    hideAlternates();
    setPreview(-1);
    m_layer = l;
    buildLayout();
    emit layoutChanged();
    if (barBefore != barVisible())
        updateCandidates();
}

QVariant KeyboardEngine::focusQuery(int query)
{
    return QInputMethod::queryFocusObject(Qt::InputMethodQuery(query), QVariant());
}

QVariantMap KeyboardEngine::stallWatch(double thresholdMs)
{
    const QVariantMap result { { QStringLiteral("count"), m_stallCount },
                               { QStringLiteral("totalMs"), m_stallTotal },
                               { QStringLiteral("maxMs"), m_stallMax } };
    m_stallCount = 0;
    m_stallTotal = m_stallMax = m_stallLast = 0;
    m_stallThreshold = thresholdMs;
    if (thresholdMs <= 0) {
        delete m_stallTimer;
        m_stallTimer = nullptr;
        return result;
    }
    if (!m_stallTimer) {
        m_stallTimer = new QTimer(this);
        m_stallTimer->setTimerType(Qt::PreciseTimer);
        m_stallTimer->setInterval(1);
        connect(m_stallTimer, &QTimer::timeout, this, [this] {
            const double t = monotonicMs();
            const double late = t - m_stallLast;
            if (m_stallLast > 0 && late > m_stallThreshold) {
                ++m_stallCount;
                m_stallTotal += late;
                m_stallMax = std::max(m_stallMax, late);
            }
            m_stallLast = t;
        });
    }
    m_stallTimer->start();
    return result;
}

void KeyboardEngine::reset()
{
    cancelAll();
    m_type = typeForHints();
    m_layer = (m_hints & Qt::ImhPreferNumbers) && !isPad() ? kNumbers : kLetters;
    m_autoReturn = false;
    m_shift = ShiftOff;
    m_shiftAuto = false;
    m_lastShiftDownMs = -1000;
    m_lastSpaceMs = -1000;
    m_correctionOriginal.clear();
    m_correctionApplied.clear();
    m_correctionBoundary.clear();
    m_correctionReopened = false;
    m_contextDirty = false;
    m_contextTimer.stop();
    m_resyncTimer.stop();
    m_pendingEchoes.clear();
    m_contextEchoed = false;
    m_before = m_contextKnown ? m_text.left(qBound(0, m_cursor, int(m_text.size()))) : QString();
    buildLayout();
    emit layoutChanged();
    emit shiftStateChanged();
    emit returnKeyChanged();
    updateAutoCap();
    updateCandidates();
}

void KeyboardEngine::nextLanguage()
{
    if (m_languages.size() < 2)
        return;
    const int i = int(m_languages.indexOf(m_language));
    setLanguage(m_languages.at((i + 1) % m_languages.size()));
    emit languageSwitched(m_layout.value(QStringLiteral("name")).toString());
}

// ------------------------------------------------------------------ alternates

void KeyboardEngine::showAlternates(int touchId)
{
    Touch *t = touch(touchId);
    if (!t || t->key < 0)
        return;
    const Key &k = m_keys.at(t->key);
    QStringList texts { keyText(t->key) };
    const bool up = lettersLayer() && m_shift != ShiftOff;
    for (const QString &a : k.alternates)
        texts.append(up ? upper(a) : a);
    const int n = int(texts.size());
    const qreal cw = kAltCellWidth, ch = kAltCellHeight;
    const qreal cx = k.rect.center().x();
    const bool growLeft = cx > m_width / 2;
    const qreal y = k.rect.top() - 10 - ch;
    const qreal baseLeft = cx - cw / 2;
    qreal stripX = growLeft ? baseLeft + cw - n * cw : baseLeft;
    qreal dx = 0;
    if (stripX < kSideInset)
        dx = kSideInset - stripX;
    else if (stripX + n * cw > m_width - kSideInset)
        dx = m_width - kSideInset - (stripX + n * cw);
    stripX += dx;
    m_altCells.clear();
    for (int i = 0; i < n; ++i) {
        const qreal x = (growLeft ? baseLeft - i * cw : baseLeft + i * cw) + dx;
        QVariantMap c;
        c.insert(QStringLiteral("text"), texts.at(i));
        c.insert(QStringLiteral("x"), x);
        c.insert(QStringLiteral("y"), y);
        c.insert(QStringLiteral("width"), cw);
        c.insert(QStringLiteral("height"), ch);
        m_altCells.append(c);
    }
    m_altTexts = texts;
    m_altRect = QRectF(stripX, y, n * cw, ch);
    m_altKey = t->key;
    m_altTouch = touchId;
    m_altIndex = 0;
    setPreview(-1);
    emit alternatesChanged();
    emit haptic(QStringLiteral("selection"));
    updateAlternatesHighlight(t->last);
}

void KeyboardEngine::hideAlternates()
{
    if (m_altKey < 0)
        return;
    m_altKey = -1;
    m_altTouch = -1;
    m_altIndex = -1;
    m_altCells.clear();
    m_altTexts.clear();
    m_altRect = QRectF();
    emit alternatesChanged();
}

void KeyboardEngine::updateAlternatesHighlight(const QPointF &p)
{
    if (m_altKey < 0)
        return;
    int idx = -1;
    const QRectF key = m_keys.at(m_altKey).rect;
    if (p.y() <= key.bottom() + kAltCancelBelow) {
        qreal bestDist = 1e9;
        for (int i = 0; i < m_altCells.size(); ++i) {
            const QVariantMap c = m_altCells.at(i).toMap();
            const qreal x0 = c.value(QStringLiteral("x")).toReal();
            const qreal x1 = x0 + c.value(QStringLiteral("width")).toReal();
            const qreal d = p.x() < x0 ? x0 - p.x() : (p.x() > x1 ? p.x() - x1 : 0);
            if (d < bestDist) {
                bestDist = d;
                idx = i;
            }
        }
    }
    if (idx == m_altIndex)
        return;
    m_altIndex = idx;
    emit alternatesChanged();
    if (idx >= 0)
        emit haptic(QStringLiteral("selection"));
}

// ------------------------------------------------------------------ trackpad

void KeyboardEngine::enterTrackpad(int touchId)
{
    Touch *t = touch(touchId);
    if (!t)
        return;
    m_trackpadTouch = touchId;
    m_trackpadExtend = false;
    m_trackpadOffset = QPointF();
    m_trackpadAccum = QPointF();
    m_trackpadSpeed = 0;
    setPreview(-1);
    emit haptic(QStringLiteral("impact"));
    emit trackpadChanged();
    emit trackpadMoved();
    emitPressed();
}

void KeyboardEngine::exitTrackpad()
{
    if (m_trackpadTouch < 0)
        return;
    m_trackpadTouch = -1;
    m_trackpadExtend = false;
    emit trackpadChanged();
    emitPressed();
}

void KeyboardEngine::moveTrackpad(Touch &t, const QPointF &p, qint64 nowMs)
{
    const QPointF d = p - t.last;
    const qreal dt = std::max<qint64>(1, nowMs - t.lastMs) / 1000.0;
    const qreal v = std::hypot(d.x(), d.y()) / dt;
    m_trackpadSpeed = m_trackpadSpeed * 0.5 + v * 0.5;
    qreal gain = 1.0;
    if (m_trackpadSpeed >= 1000)
        gain = 1.8;
    else if (m_trackpadSpeed > 300)
        gain = 1.0 + 0.8 * (m_trackpadSpeed - 300) / 700;
    const QPointF delta = d * gain;
    m_trackpadOffset += delta;
    emit trackpadMoved();
    if (!m_trackpadArrowKeys)
        return;
    m_trackpadAccum += delta;
    const int mods = m_trackpadExtend ? int(Qt::ShiftModifier) : 0;
    while (m_trackpadAccum.x() >= kTrackpadStepX) {
        emit keyAction(Qt::Key_Right, mods);
        m_trackpadAccum.rx() -= kTrackpadStepX;
    }
    while (m_trackpadAccum.x() <= -kTrackpadStepX) {
        emit keyAction(Qt::Key_Left, mods);
        m_trackpadAccum.rx() += kTrackpadStepX;
    }
    while (m_trackpadAccum.y() >= kTrackpadStepY) {
        emit keyAction(Qt::Key_Down, mods);
        m_trackpadAccum.ry() -= kTrackpadStepY;
    }
    while (m_trackpadAccum.y() <= -kTrackpadStepY) {
        emit keyAction(Qt::Key_Up, mods);
        m_trackpadAccum.ry() += kTrackpadStepY;
    }
}

// ------------------------------------------------------------------ predictions

void KeyboardEngine::scheduleDictionary()
{
    // Coalesces the property writes of the QML declaration (language, systemDictionary)
    // into one load, started once the event loop runs.
    m_dictionaryTimer.start(0);
}

void KeyboardEngine::startDictionaryJob()
{
    if (m_dictionaryLoaded)
        return;
    if (m_dictionaryJob.valid() && m_jobLanguage == m_language && m_jobSystemDictionary == m_systemDictionary)
        return;
    if (m_dictionaryJob.valid())
        m_dictionaryJob.wait();   // a load for old settings: let it finish, drop it
    m_jobLanguage = m_language;
    m_jobSystemDictionary = m_systemDictionary;
    m_dictionaryJob = std::async(std::launch::async, [language = m_language, system = m_systemDictionary] {
        WordPredictor p;
        p.load(language, system);
        return p;
    });
}

void KeyboardEngine::ensureDictionary()
{
    if (m_dictionaryLoaded)
        return;
    m_dictionaryLoaded = true;
    m_dictionaryTimer.stop();
    if (m_dictionaryJob.valid() && m_jobLanguage == m_language && m_jobSystemDictionary == m_systemDictionary) {
        m_predictor.adoptWords(m_dictionaryJob.get());   // normally done long before the first key
        return;
    }
    if (m_dictionaryJob.valid())
        m_dictionaryJob.wait();
    m_dictionaryJob = {};
    const QStringList learned = m_predictor.learnedWords();
    m_predictor.load(m_language, m_systemDictionary);
    m_predictor.setLearnedWords(learned);
}

void KeyboardEngine::reloadLearned()
{
    QStringList words;
    if (!m_learnedFile.isEmpty()) {
        QFile f(m_learnedFile);
        if (f.open(QIODevice::ReadOnly)) {
            QTextStream in(&f);
            while (!in.atEnd()) {
                const QString w = in.readLine().trimmed();
                if (!w.isEmpty())
                    words.append(w);
            }
        }
    }
    m_predictor.setLearnedWords(words);
}

void KeyboardEngine::saveLearned()
{
    if (m_learnedFile.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_learnedFile).absolutePath());
    QSaveFile f(m_learnedFile);
    if (!f.open(QIODevice::WriteOnly))
        return;
    QTextStream out(&f);
    for (const QString &w : m_predictor.learnedWords())
        out << w << '\n';
    out.flush();
    f.commit();
}

void KeyboardEngine::setCandidates(const QStringList &c, int highlighted)
{
    QStringList v = c;
    while (v.size() < 3)
        v.append(QString());
    while (v.size() > 3)
        v.removeLast();
    if (v == m_candidates && highlighted == m_highlighted)
        return;
    m_candidates = v;
    m_highlighted = highlighted;
    emit candidatesChanged();
}

void KeyboardEngine::updateCandidates()
{
    if (m_asynchronous && barVisible()) {
        // The key goes out first; the lookup (a scan of the word list) follows once the
        // event loop has flushed it to the client, and only for the latest text.
        m_candidatesDirty = true;
        m_candidateTimer.start();
        return;
    }
    computeCandidates();
}

void KeyboardEngine::flushCandidates()
{
    if (!m_candidatesDirty)
        return;
    computeCandidates();
}

void KeyboardEngine::computeCandidates()
{
    m_candidatesDirty = false;
    m_candidateTimer.stop();
    if (!barVisible()) {
        setCandidates({}, -1);
        return;
    }
    ensureDictionary();
    const QString word = currentWord();
    if (!m_correctionOriginal.isEmpty()) {
        if (m_correctionReopened && m_before.endsWith(m_correctionApplied)) {
            const auto s = m_predictor.suggest(word, 2);
            QStringList c { quoted(m_correctionOriginal) };
            c.append(s.others);
            setCandidates(c, -1);
            return;
        }
        if (!m_correctionReopened && m_before.endsWith(m_correctionApplied + m_correctionBoundary)) {
            setCandidates({ quoted(m_correctionOriginal) }, -1);
            return;
        }
        m_correctionOriginal.clear();
        m_correctionApplied.clear();
        m_correctionBoundary.clear();
        m_correctionReopened = false;
    }
    if (word.isEmpty()) {
        QStringList c;
        if (m_before.isEmpty() && !secure() && m_type != QLatin1String("email") && m_type != QLatin1String("url")) {
            for (const QJsonValue &v : m_layout.value(QStringLiteral("sentenceStarters")).toArray())
                c.append(v.toString());
        } else if (m_before.endsWith(QLatin1Char(' '))) {
            QString b = m_before;
            while (!b.isEmpty() && b.back().isSpace())
                b.chop(1);
            int j = int(b.size());
            while (j > 0 && isWordChar(b.at(j - 1)))
                --j;
            const QString prev = b.mid(j);
            if (!prev.isEmpty()) {
                const QStringList next = m_predictor.nextWords(prev, 3);
                // Centre slot first.
                if (next.size() == 1)
                    c = QStringList { QString(), next.at(0) };
                else if (next.size() >= 2)
                    c = QStringList { next.value(1), next.at(0), next.value(2) };
            }
        }
        setCandidates(c, -1);
        return;
    }
    const auto s = m_predictor.suggest(word, 3);
    if (!s.correction.isEmpty()) {
        setCandidates({ quoted(word), s.correction, s.others.value(0) }, autoCorrectAllowed() ? 1 : -1);
    } else {
        setCandidates({ quoted(word), s.others.value(0), s.others.value(1) }, -1);
    }
}

void KeyboardEngine::tapCandidate(int slot)
{
    flushContext();
    const QString text = m_candidates.value(slot);
    if (text.isEmpty())
        return;
    emit haptic(QStringLiteral("selection"));
    emit keySound(QStringLiteral("letter"));
    const bool quotedSlot = isQuoted(text);
    const QString raw = unquoted(text);

    // Revert an auto-correction: put the original word back and never correct it again.
    if (quotedSlot && !m_correctionOriginal.isEmpty()) {
        QString remove;
        QString add;
        if (m_correctionReopened && m_before.endsWith(m_correctionApplied)) {
            remove = m_correctionApplied;
            add = m_correctionOriginal + QLatin1Char(' ');
        } else if (m_before.endsWith(m_correctionApplied + m_correctionBoundary)) {
            remove = m_correctionApplied + m_correctionBoundary;
            add = m_correctionOriginal + m_correctionBoundary;
        }
        m_predictor.learn(m_correctionOriginal);
        saveLearned();
        m_correctionOriginal.clear();
        m_correctionApplied.clear();
        m_correctionBoundary.clear();
        m_correctionReopened = false;
        if (!remove.isEmpty()) {
            outDelete(int(remove.size()), int(remove.size()));
            outCommit(add);
        }
        m_lastSpaceMs = -1000;
        updateAutoCap();
        updateCandidates();
        return;
    }

    const QString word = currentWord();
    if (quotedSlot) {
        m_predictor.learn(raw);
        saveLearned();
    }
    const QString next = m_contextKnown && m_cursor < m_text.size() ? m_text.mid(m_cursor, 1) : QString();
    static const QString closing = QStringLiteral(" .,;:!?)]}\"'’”");
    const bool space = next.isEmpty() || !closing.contains(next);
    QString add = raw;
    if (space)
        add += QLatin1Char(' ');
    if (!word.isEmpty())
        outDelete(int(word.size()), int(word.size()));
    outCommit(add);
    m_lastSpaceMs = -1000;
    m_correctionOriginal.clear();
    m_correctionReopened = false;
    if (m_shift == ShiftOn && m_shiftHeldTouch < 0)
        setShift(ShiftOff);
    updateAutoCap();
    updateCandidates();
}

// ------------------------------------------------------------------ output

void KeyboardEngine::outCommit(const QString &text)
{
    const QString expected = m_before + text;
    m_contextTouched = false;
    m_selfEdit = true;
    emit commitText(text);
    m_selfEdit = false;
    if (m_contextKnown && m_contextTouched) {
        m_before = contextBefore();
        m_pendingEchoes.clear();
        m_contextEchoed = true;
    } else {
        m_before = expected;
        expectEcho(expected);
    }
}

void KeyboardEngine::outDelete(int count, int keyPresses)
{
    const QString start = m_before;
    const QString expected = count > 0 ? m_before.left(std::max(0, int(m_before.size()) - count)) : m_before;
    m_contextTouched = false;
    m_selfEdit = true;
    emit deleteBackward(count, keyPresses);
    m_selfEdit = false;
    if (m_contextKnown && m_contextTouched) {
        m_before = contextBefore();
        m_pendingEchoes.clear();
        m_contextEchoed = true;
        return;
    }
    m_before = expected;
    if (count <= 0)
        return;     // a selection or unknown text: what the owner reports next is the truth
    // Sent as key presses the owner reports the text after each one: expect every step.
    if (keyPresses > 1) {
        QTextBoundaryFinder bf(QTextBoundaryFinder::Grapheme, start);
        bf.toEnd();
        for (int i = 1; i < keyPresses; ++i) {
            const qsizetype prev = bf.toPreviousBoundary();
            if (prev <= expected.size())
                break;
            expectEcho(start.left(prev));
        }
    }
    expectEcho(expected);
}
