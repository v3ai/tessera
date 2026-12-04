#include "voiceintents.h"

#include <QHash>
#include <QQmlEngine>
#include <QRegularExpression>
#include <algorithm>
#include <vector>

namespace {

using RE = QRegularExpression;

RE re(const QString &pattern) { return RE(pattern, RE::CaseInsensitiveOption); }
// Compiled once per call site.
#define RX(str) []() -> const RE & { static const RE r = re(QStringLiteral(str)); return r; }()
#define Q(str) QStringLiteral(str)

QString cap(const QRegularExpressionMatch &m, int group = 1) { return m.captured(group).trimmed(); }

// ----------------------------------------------------------------------------------------
// spoken numbers -> digits

QString numberWordsToDigits(const QString &in)
{
    static const QHash<QString, int> nw = {
        {"zero", 0},      {"oh", -1},       {"one", 1},       {"two", 2},        {"three", 3},     {"four", 4},
        {"five", 5},      {"six", 6},       {"seven", 7},     {"eight", 8},      {"nine", 9},      {"ten", 10},
        {"eleven", 11},   {"twelve", 12},   {"thirteen", 13}, {"fourteen", 14},  {"fifteen", 15},  {"sixteen", 16},
        {"seventeen", 17}, {"eighteen", 18}, {"nineteen", 19}, {"twenty", 20},   {"thirty", 30},   {"forty", 40},
        {"fifty", 50},    {"sixty", 60},    {"seventy", 70},  {"eighty", 80},    {"ninety", 90},
    };
    const QStringList toks = in.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    QStringList out;
    for (int i = 0; i < toks.size(); ++i) {
        const QString t = toks.at(i).toLower();
        if (t == QLatin1String("hundred")) {
            bool ok = false;
            const int n = out.isEmpty() ? 0 : out.last().toInt(&ok);
            if (ok && n >= 1 && n <= 9)
                out.last() = QString::number(n * 100);
            else
                out << Q("100");
            continue;
        }
        const auto it = nw.constFind(t);
        if (it == nw.constEnd() || it.value() < 0) {
            out << toks.at(i);
            continue;
        }
        int v = it.value();
        if (v >= 20 && v % 10 == 0 && i + 1 < toks.size()) {
            const auto u = nw.constFind(toks.at(i + 1).toLower());
            if (u != nw.constEnd() && u.value() >= 1 && u.value() <= 9) {
                v += u.value();
                ++i;
            }
        }
        out << QString::number(v);
    }
    // "five five oh one": an "oh" next to a digit is a zero
    auto isDigits = [](const QString &t) { return !t.isEmpty() && t.at(0).isDigit(); };
    for (int i = 0; i < out.size(); ++i)
        if (out.at(i).compare(QLatin1String("oh"), Qt::CaseInsensitive) == 0
            && ((i > 0 && isDigits(out.at(i - 1))) || (i + 1 < out.size() && isDigits(out.at(i + 1)))))
            out[i] = Q("0");
    return out.join(QLatin1Char(' '));
}

// ----------------------------------------------------------------------------------------
// normalisation

struct Replacement {
    RE re;
    QString with;
};

const std::vector<Replacement> &slips()
{
    static const std::vector<Replacement> r = {
        {re(Q("\\b(?:wi[ -]?fi|why[ -]?fi|y[ -]fi|wi[ -]five|white fi|wi[ -]fy|weifai)\\b")), Q("wifi")},
        {re(Q("\\bblue[ -]?tooth\\b")), Q("bluetooth")},
        {re(Q("\\b(?:flash[ -]?lights?|torch(?:light)?|lantern|flash)\\b")), Q("flashlight")},
        {re(Q("\\b(?:air[ -]?plane|aero[ -]?plane|flight) mode\\b")), Q("airplane mode")},
        {re(Q("\\b(?:do not disturb|don'?t disturb|do not disturbed|dont disturb|dnd|focus mode)\\b")), Q("dnd")},
        {re(Q("\\b(?:low[ -]?power(?: mode)?|battery saver(?: mode)?|power sav(?:er|ing)(?: mode)?|battery saving(?: mode)?)\\b")), Q("lowpower")},
        {re(Q("\\b(?:dark(?: mode| theme| appearance)|night mode)\\b")), Q("darkmode")},
        {re(Q("\\b(?:light(?: mode| theme| appearance)|day mode)\\b")), Q("lightmode")},
        {re(Q("\\b(?:night shift|night light)\\b")), Q("nightshift")},
        {re(Q("\\bturn of\\b")), Q("turn off")},
        {re(Q("\\b(?:tern|town|torn|turned) (on|off)\\b")), Q("turn \\1")},
        {re(Q("\\bswitch of\\b")), Q("switch off")},
        {re(Q("\\b(?:time her|time are|timers)\\b")), Q("timer")},
        {re(Q("\\b(?:a larm|alarm clock|a lamb)\\b")), Q("alarm")},
        {re(Q("\\b(?:lunch|launched?)\\b")), Q("launch")},
        {re(Q("\\b(?:selfy|self e)\\b")), Q("selfie")},
        {re(Q("\\bp ?m\\b")), Q("pm")},
        {re(Q("\\ba m\\b(?! (?:to|a|an|the|big|small))")), Q("am")},
        {re(Q("\\bo'? ?clock\\b")), Q("oclock")},
        {re(Q("\\bpercent(?:age)?\\b")), Q("percent")},
        {re(Q("\\b(?:sms|text message|texts|texting)\\b")), Q("text")},
        {re(Q("\\b(?:mobile|cellular|cell) (?:data|internet)\\b")), Q("mobiledata")},
        {re(Q("\\b(?:personal )?hot[ -]?spot\\b")), Q("hotspot")},
        {re(Q("\\b(?:silence mode|silent mode|vibrate mode)\\b")), Q("silentmode")},
    };
    return r;
}

QString stripLeadFillers(QString s)
{
    static const RE lead = re(Q(
        "^(?:hey|hi|hello|ok|okay|alright|all right|so|um+|uh+|er+|erm|well|please|vera|hey vera|ok vera|okay vera|a vera|"
        "could you|can you|would you|will you|can i|could i|may i|i want you to|i want to|i wanna|i need you to|i need to|"
        "i'd like you to|i would like you to|i'd like to|i would like to|i like to|go ahead and|just|let's|lets|"
        "you can|you could|you should|kindly|now|actually|and|then|like|maybe|yeah|yes|yep|oh)\\s+"));
    for (int i = 0; i < 8; ++i) {
        const auto m = lead.match(s);
        if (!m.hasMatch())
            break;
        s = s.mid(m.capturedLength());
    }
    return s;
}

QString stripTrailFillers(QString s)
{
    static const RE trail = re(Q(
        "\\s+(?:please|for me|right now|now|thanks|thank you|thank|ok|okay|would you|can you|will you|vera|if you can|if possible|"
        "real quick|quickly|immediately|asap|then|too|again)$"));
    for (int i = 0; i < 8; ++i) {
        const auto m = trail.match(s);
        if (!m.hasMatch())
            break;
        s.chop(m.capturedLength());
    }
    return s;
}

QString normalizeImpl(const QString &text)
{
    QString s = text;
    s.replace(QChar(0x2019), QLatin1Char('\''));
    s.replace(QChar(0x2018), QLatin1Char('\''));
    s.replace(RX("[^\\w'%:+ ]"), Q(" "));
    s.replace(QLatin1Char('_'), QLatin1Char(' '));
    s.replace(QLatin1Char('%'), Q(" percent "));
    s = s.simplified();
    for (const Replacement &r : slips())
        s.replace(r.re, r.with);
    s.replace(RX("\\b(?:um+|uh+|er+|erm|hmm+|mm+)\\b"), Q(" "));
    s = numberWordsToDigits(s.simplified()).simplified();
    s.replace(RX("(?<!\\d):|:(?!\\d)"), Q(" "));
    s = stripTrailFillers(stripLeadFillers(s.simplified()));
    return s.simplified().toLower();
}

QString capitalised(QString s)
{
    s = s.trimmed();
    if (!s.isEmpty())
        s[0] = s.at(0).toUpper();
    return s;
}

QString stripArticles(QString s)
{
    for (int i = 0; i < 2; ++i)
        s.replace(RX("^(?:to|the|my|an?|up|for|on|at|with)\\s+"), QString());
    s.replace(RX("\\s+(?:app|application|please)$"), QString());
    return s.trimmed();
}

// The text as spoken with case kept: punctuation (except apostrophes) gone, fillers stripped.
QString spoken(const QString &text)
{
    QString s = text;
    s.replace(QChar(0x2019), QLatin1Char('\''));
    s.replace(RX("[,!?;:]"), Q(" "));
    s.replace(RX("\\.(?=\\s|$)"), Q(" "));
    return stripLeadFillers(s.simplified()).simplified();
}

QVariantMap intent(const QString &name, const QString &text)
{
    QVariantMap m;
    m.insert(Q("intent"), name);
    m.insert(Q("text"), text);
    return m;
}

bool numberLike(const QString &s) { return RX("^[\\d +()-]{3,}$").match(s).hasMatch(); }

bool has(const QString &s, const RE &r) { return r.match(s).hasMatch(); }

} // namespace

// ----------------------------------------------------------------------------------------

VoiceIntents::VoiceIntents(QObject *parent)
    : QObject(parent)
{
}

VoiceIntents *VoiceIntents::instance()
{
    static VoiceIntents *s = new VoiceIntents;
    return s;
}

VoiceIntents *VoiceIntents::create(QQmlEngine *, QJSEngine *)
{
    VoiceIntents *e = instance();
    QQmlEngine::setObjectOwnership(e, QQmlEngine::CppOwnership);
    return e;
}

QString VoiceIntents::normalize(const QString &text) const
{
    return normalizeImpl(text);
}

// ---------------------------------------------------------------------------- durations / times

int VoiceIntents::parseDuration(const QString &s, bool bareMinutes)
{
    double total = 0;
    QString rest = s;
    // "an hour and a half", "a minute and a half", "2 hours and a half"
    {
        const RE &nAndHalf = RX("\\b(\\d+(?:\\.\\d+)?|an?)\\s*(hours?|hrs?|hr|minutes?|mins?|min)\\s+and (?:a )?half\\b");
        auto it0 = nAndHalf.globalMatch(rest);
        while (it0.hasNext()) {
            const auto m = it0.next();
            const double n = m.captured(1).isEmpty() || m.captured(1).at(0).isLetter() ? 1.0 : m.captured(1).toDouble();
            total += (n + 0.5) * (m.captured(2).at(0).toLower() == QLatin1Char('h') ? 3600 : 60);
        }
        rest.replace(nAndHalf, Q(" "));
    }
    const RE &half = RX("\\bhalf (?:an |a )?hour\\b");
    const RE &quarter = RX("\\b(?:a |an )?quarter(?: of an| of a)? hour\\b");
    if (has(rest, half)) {
        total += 1800;
        rest.replace(half, Q(" "));
    }
    if (has(rest, quarter)) {
        total += 900;
        rest.replace(quarter, Q(" "));
    }
    const RE &unit = RX("(?:\\b(\\d+(?:\\.\\d+)?)|\\b(an?)\\b)\\s*(and (?:a )?half\\s+)?(hours?|hrs?|hr|h|minutes?|mins?|min|m|seconds?|secs?|sec|s)\\b");
    bool any = false;
    auto it = unit.globalMatch(rest);
    while (it.hasNext()) {
        const auto m = it.next();
        const QString u = m.captured(4).toLower();
        if (m.captured(1).isEmpty() && u.size() == 1)
            continue; // a lone "a m" / "a s" is not a duration
        double n = m.captured(1).isEmpty() ? 1.0 : m.captured(1).toDouble();
        if (!m.captured(3).isEmpty())
            n += 0.5;
        total += n * (u.at(0) == QLatin1Char('h') ? 3600 : u.at(0) == QLatin1Char('m') ? 60 : 1);
        any = true;
    }
    if (!any && total == 0 && bareMinutes) {
        const auto m = RX("\\b(\\d+(?:\\.\\d+)?)\\b").match(rest);
        if (m.hasMatch())
            total = m.captured(1).toDouble() * 60;
    }
    return int(total + 0.5);
}

QVariantMap VoiceIntents::parseTime(const QString &s, bool preferMorning)
{
    auto done = [](int hour, int minute, const QString &ampm, bool ambiguous) {
        QVariantMap out;
        if (hour < 0 || hour > 23 || minute < 0 || minute > 59)
            return out;
        out.insert(Q("hour"), hour);
        out.insert(Q("minute"), minute);
        out.insert(Q("ampm"), ampm);
        out.insert(Q("ambiguous"), ambiguous);
        return out;
    };
    if (has(s, RX("\\bnoon\\b|\\bmidday\\b")))
        return done(12, 0, Q("pm"), false);
    if (has(s, RX("\\bmidnight\\b")))
        return done(0, 0, Q("am"), false);

    QString mer;
    if (has(s, RX("\\b(?:pm|afternoon|evening|tonight|night)\\b")))
        mer = Q("pm");
    else if (has(s, RX("\\b(?:am|morning)\\b")))
        mer = Q("am");
    auto apply = [&](int h, int m) {
        if (h > 12)
            return done(h, m, Q("pm"), false);
        if (h == 0)
            return done(0, m, Q("am"), false);
        if (mer == QLatin1String("pm"))
            return done(h == 12 ? 12 : h + 12, m, mer, false);
        if (mer == QLatin1String("am"))
            return done(h == 12 ? 0 : h, m, mer, false);
        if (preferMorning && h >= 1 && h <= 11) // an alarm for "7" is the morning one
            return done(h, m, Q("am"), false);
        return done(h, m, QString(), true); // 1..12 with no am/pm: the next such time
    };
    auto m = RX("\\b(\\d{1,2}) past (\\d{1,2})\\b").match(s);
    if (m.hasMatch() && m.captured(1).toInt() < 60)
        return apply(m.captured(2).toInt(), m.captured(1).toInt());
    m = RX("\\b(\\d{1,2}) (?:to|till|of) (\\d{1,2})\\b").match(s);
    if (m.hasMatch() && m.captured(1).toInt() > 0 && m.captured(1).toInt() < 60) {
        int h = m.captured(2).toInt() - 1;
        if (h <= 0)
            h += 12;
        return apply(h, 60 - m.captured(1).toInt());
    }
    m = RX("\\b(\\d{1,2}) 0 (\\d)\\b").match(s); // "seven oh five"
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), m.captured(2).toInt());
    m = RX("\\bhalf past (\\d{1,2})\\b").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), 30);
    m = RX("\\bquarter past (\\d{1,2})\\b").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), 15);
    m = RX("\\bquarter (?:to|till|of) (\\d{1,2})\\b").match(s);
    if (m.hasMatch()) {
        int h = m.captured(1).toInt() - 1;
        if (h <= 0)
            h += 12;
        return apply(h, 45);
    }
    m = RX("\\b(\\d{1,2})\\s*oclock\\b").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), 0);
    m = RX("\\b(\\d{1,2}):(\\d{2})\\b").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), m.captured(2).toInt());
    m = RX("\\b(\\d{1,2}) (\\d{2})\\b").match(s);
    if (m.hasMatch() && m.captured(2).toInt() < 60)
        return apply(m.captured(1).toInt(), m.captured(2).toInt());
    m = RX("\\b(\\d{1,2})(\\d{2})\\b").match(s);
    if (m.hasMatch() && m.captured(2).toInt() < 60 && m.captured(1).toInt() <= 24)
        return apply(m.captured(1).toInt(), m.captured(2).toInt());
    m = RX("\\b(\\d{1,2})\\s*(?:am|pm)\\b").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), 0);
    m = RX("\\b(?:for|at|to|by|around)\\s+(\\d{1,2})\\b(?!\\s*(?:minutes?|mins?|seconds?|secs?|hours?|percent))").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), 0);
    m = RX("^(\\d{1,2})(?: (?:in the morning|in the evening|in the afternoon|at night))?$").match(s);
    if (m.hasMatch())
        return apply(m.captured(1).toInt(), 0);
    return {};
}

// ---------------------------------------------------------------------------- parse

QVariantMap VoiceIntents::parse(const QString &text) const
{
    const QString s = normalizeImpl(text);
    QVariantMap r;
    auto with = [&](const QString &name) {
        r = intent(name, s);
        return r;
    };
    if (s.isEmpty())
        return with(Q("unknown"));

    // ---- dismiss / chat / help
    if (has(s, RX("^(?:never ?mind|cancel|forget it|forget about it|stop|nothing|no|no thanks|dismiss|close|go away|that'?s all|that is all|exit|quit|be quiet|shut up|enough|done|bye|goodbye|good bye|see you)$")))
        return with(Q("cancel"));
    if (has(s, RX("^(?:what can you do|what do you do|help|help me|what can i (?:say|ask)|what can i say to you|how can you help|how do you work|what are your (?:commands|abilities|skills)|what are you able to do|show me what you can do|what are you|who are you|what is your name|what'?s your name|tell me about yourself)$")))
        return with(Q("help"));
    if (has(s, RX("^(?:thanks|thank you|thank you vera|thanks vera|cheers|good job|nice one|great|awesome|perfect|cool|nice|well done|you'?re the best|love you)$"))) {
        with(Q("chat"));
        r.insert(Q("what"), Q("thanks"));
        return r;
    }
    if (has(s, RX("^(?:good (?:morning|afternoon|evening|night)|how are you|how are you doing|how'?s it going|what'?s up|are you there|are you listening|you there|test|testing|hello vera|hey there|hi there|vera)$"))) {
        with(Q("chat"));
        r.insert(Q("what"), Q("greeting"));
        return r;
    }

    // ---- timers and alarms
    const bool timerWord = has(s, RX("\\b(?:timer|countdown|count down|stopwatch)\\b"));
    const bool alarmWord = has(s, RX("\\b(?:alarms?|wake me(?: up)?|wake up call)\\b"));
    // Only a request that opens with the cancel word cancels ("set a timer to turn off the oven" does not).
    const bool cancelWord = has(s, RX("^(?:cancel|stop|delete|remove|clear|turn off|switch off|dismiss|disable|kill|end|reset|get rid of)\\b"))
        || has(s, RX("\\b(?:timers?|alarms?)\\s+(?:off|cancel(?:l?ed)?)$"));
    if (timerWord && cancelWord)
        return with(Q("timer.cancel"));
    if (alarmWord && cancelWord)
        return with(Q("alarm.cancel"));
    if (timerWord && has(s, RX("\\b(?:how (?:much |long )?(?:time |long )?(?:is )?left|time left|remaining|how long)\\b")))
        return with(Q("timer.status"));
    if (timerWord || has(s, RX("^(?:remind me in|count down(?: from)?|start counting)\\b"))) {
        with(Q("timer"));
        const int secs = parseDuration(s, true);
        if (secs > 0)
            r.insert(Q("seconds"), secs);
        else
            r.insert(Q("missing"), Q("duration"));
        return r;
    }
    if (alarmWord) {
        with(Q("alarm"));
        const bool relative = has(s, RX("\\bin\\s+(?:an?|\\d+)\\b.*\\b(?:hours?|hrs?|minutes?|mins?|min)\\b|\\bfrom now\\b"));
        if (relative && parseDuration(s) > 0) {
            r.insert(Q("seconds"), parseDuration(s));
            return r;
        }
        const QVariantMap t = parseTime(s, true);
        if (t.isEmpty())
            r.insert(Q("missing"), Q("time"));
        for (auto it = t.cbegin(); it != t.cend(); ++it)
            r.insert(it.key(), it.value());
        return r;
    }

    // ---- camera
    if (has(s, RX("\\b(?:selfie|take (?:an? |another |some )?(?:photos?|pictures?|pics?|photographs?|snaps?|shots?)|snap an? (?:photo|picture)|capture an? (?:photo|picture)|(?:photo|picture) of (?:me|myself|this)|front camera)\\b"))) {
        with(Q("camera"));
        r.insert(Q("kind"), has(s, RX("selfie|front camera|of (?:me|myself)")) ? Q("selfie") : Q("photo"));
        return r;
    }

    // ---- calls and texts
    {
        const auto m = RX("^(?:call(?: up| back)?|phone|dial|ring|give (?:an? )?(?:call|ring|buzz) to|make (?:an? )?(?:phone )?call(?: to)?|place (?:an? )?(?:phone )?call(?: to)?|start (?:an? )?call(?: with)?)(?:\\s+(.*))?$").match(s);
        if (m.hasMatch()) {
            with(Q("call"));
            QString who = m.captured(1);
            who.replace(RX("\\s+(?:on|using|with|via|at)\\s+(?:his|her|their|the|my)?\\s*(?:mobile|cell|cellphone|work|home|phone|speaker|speakerphone|number)\\b.*$"), QString());
            who = stripArticles(who);
            who.replace(RX("\\s+(?:on the phone|a call|up)$"), QString());
            who = stripArticles(who);
            if (who.isEmpty() || has(who, RX("^(?:a call|someone|somebody|a friend|a number)$")))
                r.insert(Q("missing"), Q("contact"));
            else if (numberLike(who))
                r.insert(Q("number"), QString(who).remove(QLatin1Char(' ')));
            else
                r.insert(Q("contact"), who);
            return r;
        }
        const QString orig = spoken(text);
        const auto lk = RX("^let (.+?) know (?:that )?(.+)$").match(orig);
        if (lk.hasMatch()) {
            with(Q("text"));
            r.insert(Q("contact"), stripArticles(normalizeImpl(lk.captured(1))));
            r.insert(Q("message"), capitalised(lk.captured(2)));
            return r;
        }
        const bool textVerb = has(s, RX("^(?:text(?: back)?|message|msg|write to|write an? (?:text|message)|tell(?! me)|shoot an? (?:text|message)|drop an? (?:text|message)|send (?:an? |another )?(?:text|message|msg))\\b"));
        if (textVerb) {
            with(Q("text"));
            QString o = orig;
            o.replace(RX("^(?:text(?: back)?|message|msg|sms|send (?:an? |another )?(?:text message|text|message|msg|sms)(?:\\s+to)?|write (?:an? )?(?:text message|text|message)(?:\\s+to)?|write to|tell|shoot (?:an? )?(?:text message|text|message)(?: to)?|drop (?:an? )?(?:text message|text|message)(?: to)?)\\s*"), QString());
            o = stripArticles(o);
            const auto sp = RX("^(.+?)\\s+(?:(?:and )?(?:saying|says|say|to say|that says|that say|with the message|with message|with the text|asking|and ask(?: (?:him|her|them))?|and tell (?:him|her|them)|telling (?:him|her|them)|to tell (?:him|her|them))\\s+(?:that\\s+)?|that\\s+)(.+)$").match(o);
            if (sp.hasMatch()) {
                r.insert(Q("contact"), stripArticles(normalizeImpl(sp.captured(1))));
                r.insert(Q("message"), capitalised(sp.captured(2)));
            } else if (o.isEmpty()) {
                r.insert(Q("missing"), Q("contact"));
            } else {
                r.insert(Q("rest"), o);
            }
            return r;
        }
    }

    // ---- media
    {
        auto media = [&](const QString &action) {
            with(Q("media"));
            r.insert(Q("action"), action);
            return r;
        };
        if (has(s, RX("^(?:play (?:the )?next(?: (?:song|track|one))?|next(?: (?:song|track|one))?|skip(?: (?:this|the|that))?(?: (?:song|track|one))?|skip ahead|go to (?:the )?next(?: (?:song|track))?)$")))
            return media(Q("next"));
        if (has(s, RX("^(?:play (?:the )?(?:previous|last)(?: (?:song|track|one))?|(?:previous|last)(?: (?:song|track|one))?|go back(?: (?:a|one|to the previous) ?(?:song|track))?|rewind|back(?: (?:a|one) (?:song|track))?|play that again)$")))
            return media(Q("previous"));
        if (has(s, RX("^(?:pause|pause (?:the |this |my )?(?:music|song|track|playback|audio|podcast|playing)|stop (?:the |this |my )?(?:music|song|track|playback|audio|podcast|playing)|stop playing(?: music)?|hold (?:the )?music|pause it)$")))
            return media(Q("pause"));
        if (has(s, RX("^(?:resume|resume (?:the |my )?(?:music|song|track|playback|audio|podcast)|unpause|continue(?: playing| the music| playing music)?|keep playing|carry on playing|un ?pause(?: (?:the )?music)?)$")))
            return media(Q("play"));
        const auto pm = RX("^play(?:\\s+(.*))?$").match(s);
        if (pm.hasMatch()) {
            QString q = cap(pm);
            q.replace(RX("^(?:me )?(?:some |a |an |the |my |any )?"), QString());
            const bool generic = q.isEmpty() || has(q, RX("^(?:music|songs?|something|tunes?|audio|playlist|my music|anything|some music|it)$"));
            media(Q("play"));
            if (!generic)
                r.insert(Q("query"), q);
            return r;
        }
    }

    // ---- volume and brightness
    {
        const bool vol = has(s, RX("\\b(?:volume|louder|quieter|softer|unmute|mute)\\b|\\bsound (?:up|down)\\b|\\bturn (?:it )?(?:up|down)\\b|\\bturn (?:off )?(?:the )?sound\\b|\\btoo (?:loud|quiet|noisy|soft)\\b"));
        const bool bri = has(s, RX("\\b(?:brightness|brighter|dimmer|dim|screen light|backlight)\\b"));
        if (vol || bri) {
            with(Q("level"));
            r.insert(Q("target"), bri ? Q("brightness") : Q("volume"));
            const auto num = RX("\\b(\\d{1,3})\\s*(?:percent)?\\b").match(s);
            if (has(s, RX("\\bunmute\\b"))) {
                r.insert(Q("mode"), Q("unmute"));
            } else if (!num.hasMatch() && has(s, RX("\\bmute\\b|\\bturn (?:the )?(?:volume|sound) off\\b|\\bturn off (?:the )?(?:volume|sound)\\b"))) {
                r.insert(Q("mode"), Q("mute"));
            } else if (const auto by = RX("\\bby (\\d{1,3})\\b").match(s); by.hasMatch()) {
                // "turn it up by 20 percent": a step, not the level
                const bool down = has(s, RX("\\b(?:down|decrease|lower|reduce|less|quieter|dimmer|dim|softer|drop)\\b"));
                r.insert(Q("mode"), down ? Q("down") : Q("up"));
                r.insert(Q("by"), qBound(0, by.captured(1).toInt(), 100));
            } else if (num.hasMatch()) {
                r.insert(Q("mode"), Q("set"));
                r.insert(Q("value"), qBound(0, num.captured(1).toInt(), 100));
            } else if (has(s, RX("\\b(?:max|maximum|full|highest|all the way up|top|loudest|brightest)\\b"))) {
                r.insert(Q("mode"), Q("set"));
                r.insert(Q("value"), 100);
            } else if (has(s, RX("\\b(?:min|minimum|lowest|all the way down|quietest|dimmest|zero)\\b"))) {
                r.insert(Q("mode"), Q("set"));
                r.insert(Q("value"), 0);
            } else if (has(s, RX("\\bhalf\\b"))) {
                r.insert(Q("mode"), Q("set"));
                r.insert(Q("value"), 50);
            } else if (has(s, RX("\\b(?:down|decrease|lower|reduce|less|quieter|dimmer|dim|softer|drop|too loud|too noisy)\\b"))) {
                r.insert(Q("mode"), Q("down"));
            } else if (has(s, RX("\\b(?:up|increase|raise|higher|more|louder|brighter|boost|bump|crank|too quiet|too soft)\\b"))) {
                r.insert(Q("mode"), Q("up"));
            } else {
                r.insert(Q("mode"), Q("status"));
            }
            return r;
        }
    }

    // ---- toggles
    {
        struct Target {
            const char *id;
            const char *pattern;
        };
        static const Target targets[] = {
            {"wifi", "\\bwifi\\b"},
            {"bluetooth", "\\bbluetooth\\b"},
            {"flashlight", "\\bflashlight\\b"},
            {"dnd", "\\bdnd\\b"},
            {"airplane", "\\bairplane(?: mode)?\\b"},
            {"lowpower", "\\blowpower\\b"},
            {"darkmode", "\\bdarkmode\\b|\\blightmode\\b"},
            {"mobiledata", "\\bmobiledata\\b"},
            {"hotspot", "\\bhotspot\\b"},
            {"silent", "\\bsilentmode\\b|\\bsilent\\b"},
            {"nightshift", "\\bnightshift\\b"},
        };
        // Words that say on / off belong to their own clause: "turn off bluetooth and turn on wifi".
        QString c = s;
        QString target;
        qsizetype targetAt = -1;
        const QStringList clauses = s.split(RX("\\s+(?:and then|then|and)\\s+"));
        for (const QString &cl : clauses) {
            for (const Target &t : targets) {
                const auto m = re(QString::fromLatin1(t.pattern)).match(cl);
                if (m.hasMatch() && (targetAt < 0 || m.capturedStart() < targetAt)) {
                    target = QString::fromLatin1(t.id);
                    targetAt = m.capturedStart();
                }
            }
            if (!target.isEmpty()) {
                c = cl;
                break;
            }
        }
        const bool command = has(c, RX("\\b(?:turn|switch|set|put|enable|disable|toggle|flip|activate|deactivate|start|stop|kill|open|launch|use|connect|disconnect|shut|close|change|swap|invert|go)\\b|\\b(?:on|off)\\b"));
        if (!target.isEmpty()) {
            const bool statusQ = has(c, RX("^(?:is|are|check|what'?s|what is|tell me|status of|am i)\\b")) && !has(c, RX("\\b(?:turn|switch|set|put|enable|disable)\\b"));
            if (statusQ) {
                with(Q("toggle.status"));
                r.insert(Q("target"), target);
                return r;
            } else if (command || target == QLatin1String("flashlight")) {
                const bool settingsLink = has(c, RX("\\b(?:settings|preferences)\\b")) && !has(c, RX("\\b(?:turn|switch|enable|disable)\\b"));
                if (!settingsLink) {
                    bool on = true, known = true;
                    if (has(c, RX("\\b(?:off|disable|disabled|deactivate|stop|kill|shut|close|disconnect)\\b")))
                        on = false;
                    else if (has(c, RX("\\b(?:on|enable|enabled|activate|start|open|launch|use|connect|switch to|change to)\\b")))
                        on = true;
                    else
                        known = false; // toggle / flip / bare "flashlight"
                    if (!known && !has(c, RX("\\b(?:toggle|flip|switch|swap|invert)\\b")) && target != QLatin1String("flashlight"))
                        known = true; // "put wifi" etc: treat as on
                    if (target == QLatin1String("darkmode")) {
                        const bool lightWord = has(c, RX("\\blightmode\\b"));
                        if (has(c, RX("\\b(?:switch|change) to\\b")))
                            on = !lightWord;
                        else if (lightWord)
                            on = !on;
                    }
                    with(Q("toggle"));
                    r.insert(Q("target"), target);
                    if (known)
                        r.insert(Q("on"), on);
                    else
                        r.insert(Q("toggle"), true);
                    return r;
                }
            }
        }
    }

    // ---- open an app
    {
        const auto m = RX("^(?:open(?: up)?|launch|start|run|go to|go into|show me|show|switch to|take me to|bring up|fire up|load|use|visit)\\s+(.+)$").match(s);
        if (m.hasMatch()) {
            QString app = stripArticles(cap(m));
            app.replace(RX("^(?:app|application)\\s+"), QString());
            app = stripArticles(app);
            if (!app.isEmpty() && !has(app, RX("^(?:time|date|day|battery(?: level)?|current time|the time)$"))) {
                with(Q("open"));
                r.insert(Q("app"), app);
                return r;
            }
        }
        const auto m2 = RX("^(?:the )?(.+?) (?:app|application)$").match(s);
        if (m2.hasMatch()) {
            with(Q("open"));
            r.insert(Q("app"), cap(m2));
            return r;
        }
    }

    // ---- questions
    if (!has(s, RX("\\bdate\\b")) && has(s, RX("\\b(?:what|which)\\b.*\\bday\\b|^what'?s today$|^what is today$|\\bday of the week\\b|^(?:what )?day$")))
        return with(Q("day"));
    if (has(s, RX("\\bdate\\b|^what'?s today|^what is today")))
        return with(Q("date"));
    if (has(s, RX("\\btime\\b")) && has(s, RX("^(?:what|tell|whats|what'?s|got|have|give|show|current|do you|the|time|how|check|say|read)")))
        return with(Q("time"));
    if (has(s, RX("\\bbattery\\b|\\bcharge level\\b|\\bhow much (?:juice|power|charge)\\b|\\bam i (?:charging|low)\\b|\\bcharging\\b")))
        return with(Q("battery"));
    if (has(s, RX("\\bweather\\b|\\bforecast\\b|\\btemperature\\b|\\bwill it (?:rain|snow)\\b|\\bis it (?:going to )?(?:rain|snow|sunny|raining|snowing|hot|cold|warm)\\b|\\bumbrella\\b|\\bhow (?:hot|cold|warm)\\b")))
        return with(Q("weather"));

    // ---- web search
    {
        const auto m = RX("^(?:search(?: the| for)?(?: web| internet| online)?(?: for)?|web search(?: for)?|google|look up|look online for|look for|bing|duckduckgo|browse(?: for)?|find (?:out )?(?:about|information (?:on|about)|info (?:on|about)))\\s+(.+)$").match(s);
        if (m.hasMatch()) {
            with(Q("search"));
            QString q = cap(m);
            q.replace(RX("^(?:for|about|on)\\s+"), QString());
            r.insert(Q("query"), q);
            return r;
        }
    }

    // ---- home / lock
    if (has(s, RX("^(?:go home|home|home screen|take me home|go to (?:the )?home(?: screen)?|show (?:the )?home screen)$")))
        return with(Q("home"));
    if (has(s, RX("^(?:lock|lock (?:the )?(?:phone|screen|device)|lock it|lock my phone|put (?:the )?phone to sleep|sleep|turn off (?:the )?screen)$")))
        return with(Q("lock"));

    with(Q("unknown"));
    r.insert(Q("query"), s);
    return r;
}

namespace {
bool knownIntent(const QVariantMap &m)
{
    const QString i = m.value(QStringLiteral("intent")).toString();
    return i != QLatin1String("unknown") && i != QLatin1String("cancel") && i != QLatin1String("chat");
}
} // namespace

QVariantList VoiceIntents::parseCompound(const QString &text) const
{
    const QVariantMap full = parse(text);
    const QString fi = full.value(Q("intent")).toString();
    // A message or a search consumes the rest of the sentence: "text X saying a and b".
    if (!knownIntent(full) || fi == QLatin1String("text") || fi == QLatin1String("search"))
        return {full};
    const QString sp = spoken(text);
    const RE &sep = RX("(?:\\s*,)?\\s+(?:and then|then|and)\\s+");
    auto it = sep.globalMatch(sp);
    bool leftoverUnknown = false;
    while (it.hasNext()) {
        const auto m = it.next();
        const QString left = sp.left(m.capturedStart()), right = sp.mid(m.capturedEnd());
        // "an hour and a half", "2 and a half minutes" are one duration
        if (has(right, RX("^(?:a )?half\\b")))
            continue;
        const QVariantMap l = parse(left);
        const QVariantMap r = parse(right);
        if (knownIntent(l) && knownIntent(r)) {
            QVariantList out{l};
            // the rest (at most 3 parts in all)
            const QVariantList rest = parseCompound(right);
            for (const QVariant &v : rest)
                if (out.size() < 3)
                    out << v;
            return out;
        }
        if (knownIntent(l) && !knownIntent(r) && !has(normalizeImpl(right), RX("^\\d|^(?:half|quarter|a)\\b")))
            leftoverUnknown = true;
    }
    QVariantMap first = full;
    if (leftoverUnknown)
        first.insert(Q("partial"), true);
    return {first};
}

QVariantMap VoiceIntents::parseAnswer(const QString &kind, const QString &text) const
{
    QVariantMap r;
    r.insert(Q("ok"), false);
    const QString s = normalizeImpl(text);
    if (s.isEmpty())
        return r;
    if (kind == QLatin1String("contact")) {
        QString who = s;
        who.replace(RX("^(?:call|text|message|phone|dial|it'?s|it is|its|i said|i mean|i meant|the one|tell|to|ring)\\s+"), QString());
        who = stripArticles(who);
        if (who.isEmpty())
            return r;
        r.insert(Q("ok"), true);
        if (numberLike(who))
            r.insert(Q("number"), QString(who).remove(QLatin1Char(' ')));
        else
            r.insert(Q("contact"), who);
    } else if (kind == QLatin1String("message")) {
        QString m = spoken(text);
        m.replace(RX("^(?:say|tell (?:him|her|them)|saying|that says|write|it says)\\s+"), QString());
        if (m.isEmpty())
            return r;
        r.insert(Q("ok"), true);
        r.insert(Q("message"), capitalised(m));
    } else if (kind == QLatin1String("duration")) {
        const int secs = parseDuration(s, true);
        if (secs > 0) {
            r.insert(Q("ok"), true);
            r.insert(Q("seconds"), secs);
        }
    } else if (kind == QLatin1String("time")) {
        const QVariantMap t = parseTime(s, true);
        if (!t.isEmpty()) {
            r = t;
            r.insert(Q("ok"), true);
        }
    }
    return r;
}

// ---------------------------------------------------------------------------- fuzzy names

namespace {

int editDistance(const QString &a, const QString &b)
{
    const int n = a.size(), m = b.size();
    if (n == 0)
        return m;
    if (m == 0)
        return n;
    std::vector<int> prev2(m + 1), prev(m + 1), cur(m + 1);
    for (int j = 0; j <= m; ++j)
        prev[j] = j;
    for (int i = 1; i <= n; ++i) {
        cur[0] = i;
        for (int j = 1; j <= m; ++j) {
            const int sub = prev[j - 1] + (a.at(i - 1) == b.at(j - 1) ? 0 : 1);
            cur[j] = std::min({prev[j] + 1, cur[j - 1] + 1, sub});
            if (i > 1 && j > 1 && a.at(i - 1) == b.at(j - 2) && a.at(i - 2) == b.at(j - 1))
                cur[j] = std::min(cur[j], prev2[j - 2] + 1);
        }
        prev2 = prev;
        prev = cur;
    }
    return prev[m];
}

qreal ratio(const QString &a, const QString &b)
{
    const int mx = std::max(a.size(), b.size());
    return mx == 0 ? 1.0 : 1.0 - qreal(editDistance(a, b)) / mx;
}

// A rough sound key: "fone" and "phone" -> "fn", "kamera" and "camera" -> "kmr".
QString soundKey(QString s)
{
    s = s.toLower();
    s.remove(RX("[^a-z]"));
    s.replace(Q("ph"), Q("f"));
    s.replace(Q("ck"), Q("k"));
    s.replace(Q("kn"), Q("n"));
    s.replace(Q("wr"), Q("r"));
    s.replace(RX("c(?=[aouklrt])"), Q("k"));
    s.replace(RX("c(?=[eiy])"), Q("s"));
    s.replace(QLatin1Char('q'), QLatin1Char('k'));
    s.replace(QLatin1Char('z'), QLatin1Char('s'));
    s.replace(Q("gh"), QString());
    if (s.isEmpty())
        return s;
    QString out(s.at(0));
    for (int i = 1; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (Q("aeiouyhw").contains(c) || c == out.back())
            continue;
        out += c;
    }
    return out;
}

qreal wordSimilarity(const QString &x, const QString &y)
{
    qreal sc = ratio(x, y);
    const QString kx = soundKey(x), ky = soundKey(y);
    if (std::min(kx.size(), ky.size()) >= 2)
        sc = std::max(sc, ratio(kx, ky) * 0.92);
    return sc;
}

} // namespace

qreal VoiceIntents::similarity(const QString &a0, const QString &b0) const
{
    const QString a = a0.toLower().simplified(), b = b0.toLower().simplified();
    if (a.isEmpty() || b.isEmpty())
        return 0;
    if (a == b)
        return 1.0;
    qreal best = wordSimilarity(a, b);
    // a prefix ("cal" -> "calendar") is a near match
    if (a.size() >= 3 && b.startsWith(a))
        best = std::max(best, 0.8 + 0.15 * qreal(a.size()) / b.size());
    // word by word: "ada" ~ "ada brandt", "brandt" ~ "ada brandt"
    const QStringList ta = a.split(QLatin1Char(' ')), tb = b.split(QLatin1Char(' '));
    if (ta.size() <= tb.size() && tb.size() > 1) {
        if (ta.size() == 1) {
            // one spoken word against a full name
            qreal tokenBest = 0;
            for (const QString &y : tb)
                tokenBest = std::max(tokenBest, wordSimilarity(ta.first(), y));
            best = std::max(best, tokenBest * 0.95);
        } else {
            // every spoken word is (about) a word of the name
            int hit = 0;
            for (const QString &x : ta) {
                qreal bx = 0;
                for (const QString &y : tb)
                    bx = std::max(bx, wordSimilarity(x, y));
                if (bx >= 0.8)
                    ++hit;
            }
            if (hit == ta.size())
                best = std::max(best, 0.9);
        }
    }
    return std::min(best, 1.0);
}

QVariantMap VoiceIntents::bestMatch(const QString &query, const QStringList &candidates, qreal threshold) const
{
    int idx = -1;
    qreal best = 0;
    for (int i = 0; i < candidates.size(); ++i) {
        for (const QString &alt : candidates.at(i).split(QLatin1Char('|'), Qt::SkipEmptyParts)) {
            const qreal sc = similarity(query, alt);
            if (sc > best) {
                best = sc;
                idx = i;
            }
        }
    }
    QVariantMap r;
    r.insert(Q("index"), best >= threshold ? idx : -1);
    r.insert(Q("score"), best);
    return r;
}
