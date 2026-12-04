// Vera's language: phrasings -> intents (fillers, spoken numbers, speech-to-text slips, negatives)
// and the fuzzy name matching behind "open <app>" and "call <contact>".
#include <QJsonDocument>
#include <QJsonObject>
#include <QTest>

#include "voiceintents.h"

class TestVoiceIntents : public QObject
{
    Q_OBJECT

    static QString slot(const QVariantMap &m, const QString &k)
    {
        const QVariant v = m.value(k);
        if (v.typeId() == QMetaType::Bool)
            return v.toBool() ? QStringLiteral("true") : QStringLiteral("false");
        return v.toString();
    }

private Q_SLOTS:
    // ------------------------------------------------------------------ phrasings
    void parse_data()
    {
        QTest::addColumn<QString>("phrase");
        QTest::addColumn<QString>("intent");
        QTest::addColumn<QString>("expect"); // "key=value;key=value" that must all hold

        auto row = [](const char *phrase, const char *intent, const char *expect = "") {
            QTest::newRow(phrase) << QString::fromUtf8(phrase) << QString::fromLatin1(intent) << QString::fromLatin1(expect);
        };

        // open apps
        row("open the camera", "open", "app=camera");
        row("open camera", "open", "app=camera");
        row("Open Settings.", "open", "app=settings");
        row("launch the calculator", "open", "app=calculator");
        row("hey vera open my photos", "open", "app=photos");
        row("could you please open the browser for me", "open", "app=browser");
        row("um open uh the music app", "open", "app=music");
        row("start the clock", "open", "app=clock");
        row("go to messages", "open", "app=messages");
        row("show me the calendar", "open", "app=calendar");
        row("switch to notes", "open", "app=notes");
        row("lunch the weather app", "open", "app=weather");
        row("can you open the files app", "open", "app=files");
        row("take me to maps", "open", "app=maps");
        row("I want you to open contacts", "open", "app=contacts");
        row("calendar app", "open", "app=calendar");
        row("open wifi settings", "open", "app=wifi settings");
        row("fire up the terminal", "open", "app=terminal");
        row("bring up the phone", "open", "app=phone");

        // calls
        row("call mom", "call", "contact=mom");
        row("call my mom", "call", "contact=mom");
        row("hey vera call Ada Brandt", "call", "contact=ada brandt");
        row("please phone Sam", "call", "contact=sam");
        row("could you give a call to Jonas", "call", "contact=jonas");
        row("dial 5 5 5 0 1 0 0", "call", "number=5550100");
        row("call five five five oh one", "call", "number=55501");
        row("call nine one one", "call", "number=911");
        row("make a call to dad", "call", "contact=dad");
        row("make a phone call", "call", "missing=contact");
        row("call", "call", "missing=contact");
        row("call mom on her mobile", "call", "contact=mom");
        row("ring Priya", "call", "contact=priya");
        row("call up the dentist", "call", "contact=dentist");

        // texts
        row("text mom I'll be late", "text", "rest=mom I'll be late");
        row("text mom saying I'll be late", "text", "contact=mom;message=I'll be late");
        row("send a text to Ada saying see you at eight", "text", "contact=ada;message=See you at eight");
        row("message Sam that dinner is ready", "text", "contact=sam;message=Dinner is ready");
        row("send a message to dad", "text", "rest=dad");
        row("send a text message to Priya saying thanks", "text", "contact=priya;message=Thanks");
        row("text", "text", "missing=contact");
        row("tell Jonas that I am on my way", "text", "contact=jonas;message=I am on my way");
        row("let mom know I arrived safely", "text", "contact=mom;message=I arrived safely");
        row("hey vera send an sms to Ada saying hello", "text", "contact=ada;message=Hello");
        row("write a message to Sam", "text", "rest=sam");

        // timers
        row("set a timer for 5 minutes", "timer", "seconds=300");
        row("set a timer for five minutes", "timer", "seconds=300");
        row("timer for ten seconds", "timer", "seconds=10");
        row("start a 20 minute timer", "timer", "seconds=1200");
        row("set a timer for an hour and a half", "timer", "seconds=5400");
        row("set a timer for half an hour", "timer", "seconds=1800");
        row("set a timer for one hour and thirty minutes", "timer", "seconds=5400");
        row("set a timer for 2 and a half minutes", "timer", "seconds=150");
        row("timer for 90 seconds", "timer", "seconds=90");
        row("hey vera set a timer for twenty five minutes please", "timer", "seconds=1500");
        row("set a time her for 3 minutes", "timer", "seconds=180");
        row("start a timer", "timer", "missing=duration");
        row("set a timer", "timer", "missing=duration");
        row("set a timer for 15", "timer", "seconds=900");
        row("countdown 45 seconds", "timer", "seconds=45");
        row("timer for a quarter of an hour", "timer", "seconds=900");
        row("set a timer for 1 minute 30 seconds", "timer", "seconds=90");
        row("cancel the timer", "timer.cancel");
        row("stop my timer", "timer.cancel");
        row("how much time is left on the timer", "timer.status");

        // alarms
        row("set an alarm for 7 am", "alarm", "hour=7;minute=0;ambiguous=false");
        row("set an alarm for 7:30 am", "alarm", "hour=7;minute=30");
        row("set an alarm for seven thirty", "alarm", "hour=7;minute=30;ambiguous=false;ampm=am");
        row("wake me up at 6 in the morning", "alarm", "hour=6;ambiguous=false");
        row("set an alarm for 6 45 pm", "alarm", "hour=18;minute=45");
        row("alarm for 5 pm", "alarm", "hour=17");
        row("set alarm for noon", "alarm", "hour=12");
        row("set an alarm for midnight", "alarm", "hour=0");
        row("set an alarm for half past six", "alarm", "hour=6;minute=30");
        row("set an alarm for quarter to eight", "alarm", "hour=7;minute=45");
        row("set an alarm", "alarm", "missing=time");
        row("wake me up in 8 hours", "alarm", "seconds=28800");
        row("set an alarm for 22:15", "alarm", "hour=22;minute=15");
        row("set an a larm for 9 o'clock", "alarm", "hour=9");
        row("cancel my alarm", "alarm.cancel");
        row("delete the alarm", "alarm.cancel");

        // review fixes: clause scoping, steps, minutes past / to, "oh", halves, morning alarms
        row("turn off bluetooth and turn on wifi", "toggle", "target=bluetooth;on=false");
        row("turn on wifi and turn off bluetooth", "toggle", "target=wifi;on=true");
        row("turn on the flashlight and turn off wifi", "toggle", "target=flashlight;on=true");
        row("set a timer for 20 minutes to turn off the oven", "timer", "seconds=1200");
        row("set a timer for ten minutes to stop the laundry", "timer", "seconds=600");
        row("turn off the timer", "timer.cancel");
        row("please stop the alarm", "alarm.cancel");
        row("turn the volume up by 20 percent", "level", "target=volume;mode=up;by=20");
        row("increase the brightness by 10", "level", "target=brightness;mode=up;by=10");
        row("lower the volume by 30 percent", "level", "target=volume;mode=down;by=30");
        row("set an alarm for twenty past six", "alarm", "hour=6;minute=20");
        row("set an alarm for ten to seven", "alarm", "hour=6;minute=50");
        row("set an alarm for seven oh five", "alarm", "hour=7;minute=5");
        row("set an alarm for five past eight pm", "alarm", "hour=20;minute=5");
        row("set a timer for a minute and a half", "timer", "seconds=90");
        row("set a timer for a quarter of an hour", "timer", "seconds=900");
        row("set a timer for two hours and a half", "timer", "seconds=9000");
        row("wake me up at 7", "alarm", "hour=7;minute=0;ampm=am;ambiguous=false");
        row("wake me up at 7 tonight", "alarm", "hour=19");
        row("set an alarm for 7 in the evening", "alarm", "hour=19");
        row("set an alarm for 9", "alarm", "hour=9;ampm=am");

        // toggles
        row("turn on the flashlight", "toggle", "target=flashlight;on=true");
        row("turn off the flashlight", "toggle", "target=flashlight;on=false");
        row("turn on the flash light", "toggle", "target=flashlight;on=true");
        row("switch on the torch", "toggle", "target=flashlight;on=true");
        row("flashlight", "toggle", "target=flashlight;toggle=true");
        row("turn the flashlight off", "toggle", "target=flashlight;on=false");
        row("hey vera could you turn of the flashlight", "toggle", "target=flashlight;on=false");
        row("turn on wifi", "toggle", "target=wifi;on=true");
        row("turn on Wi-Fi", "toggle", "target=wifi;on=true");
        row("turn off wi fi", "toggle", "target=wifi;on=false");
        row("disable the wifi", "toggle", "target=wifi;on=false");
        row("enable bluetooth", "toggle", "target=bluetooth;on=true");
        row("turn on blue tooth", "toggle", "target=bluetooth;on=true");
        row("switch bluetooth off", "toggle", "target=bluetooth;on=false");
        row("turn on do not disturb", "toggle", "target=dnd;on=true");
        row("turn off don't disturb", "toggle", "target=dnd;on=false");
        row("turn on airplane mode", "toggle", "target=airplane;on=true");
        row("turn off flight mode", "toggle", "target=airplane;on=false");
        row("turn on low power mode", "toggle", "target=lowpower;on=true");
        row("turn off battery saver", "toggle", "target=lowpower;on=false");
        row("turn on dark mode", "toggle", "target=darkmode;on=true");
        row("turn off dark mode", "toggle", "target=darkmode;on=false");
        row("switch to dark mode", "toggle", "target=darkmode;on=true");
        row("switch to light mode", "toggle", "target=darkmode;on=false");
        row("turn on light mode", "toggle", "target=darkmode;on=false");
        row("turn on mobile data", "toggle", "target=mobiledata;on=true");
        row("toggle wifi", "toggle", "target=wifi;toggle=true");
        row("put the phone on silent", "toggle", "target=silent;on=true");
        row("turn on the hotspot", "toggle", "target=hotspot;on=true");
        row("is wifi on", "toggle.status", "target=wifi");
        row("is bluetooth enabled", "toggle.status", "target=bluetooth");
        row("open the flashlight", "toggle", "target=flashlight;on=true");

        // volume and brightness
        row("turn the volume up", "level", "target=volume;mode=up");
        row("turn up the volume", "level", "target=volume;mode=up");
        row("volume down", "level", "target=volume;mode=down");
        row("make it louder", "level", "target=volume;mode=up");
        row("quieter", "level", "target=volume;mode=down");
        row("set the volume to 50 percent", "level", "target=volume;mode=set;value=50");
        row("set volume to fifty", "level", "target=volume;mode=set;value=50");
        row("volume to 100%", "level", "target=volume;mode=set;value=100");
        row("mute", "level", "target=volume;mode=mute");
        row("unmute the phone", "level", "target=volume;mode=unmute");
        row("max volume", "level", "target=volume;mode=set;value=100");
        row("increase the brightness", "level", "target=brightness;mode=up");
        row("make the screen brighter", "level", "target=brightness;mode=up");
        row("brightness down", "level", "target=brightness;mode=down");
        row("dim the screen", "level", "target=brightness;mode=down");
        row("set brightness to 30 percent", "level", "target=brightness;mode=set;value=30");
        row("brightness to half", "level", "target=brightness;mode=set;value=50");
        row("lowest brightness", "level", "target=brightness;mode=set;value=0");
        row("turn it up", "level", "target=volume;mode=up");
        row("it's too loud", "level", "target=volume;mode=down");

        // questions
        row("what time is it", "time");
        row("what's the time", "time");
        row("hey vera what time is it please", "time");
        row("tell me the time", "time");
        row("do you have the time", "time");
        row("what's the date", "date");
        row("what is today's date", "date");
        row("what day is it", "day");
        row("what day is it today", "day");
        row("which day of the week is it", "day");
        row("what's my battery level", "battery");
        row("how much battery do I have left", "battery");
        row("battery", "battery");
        row("is my phone charging", "battery");
        row("what's the weather", "weather");
        row("what's the weather like today", "weather");
        row("will it rain tomorrow", "weather");
        row("weather forecast", "weather");
        row("do I need an umbrella", "weather");
        row("how cold is it outside", "weather");

        // camera
        row("take a photo", "camera", "kind=photo");
        row("take a picture", "camera", "kind=photo");
        row("take a selfie", "camera", "kind=selfie");
        row("hey vera snap a photo", "camera", "kind=photo");
        row("selfie", "camera", "kind=selfie");

        // media
        row("play music", "media", "action=play");
        row("play some music", "media", "action=play");
        row("pause the music", "media", "action=pause");
        row("pause", "media", "action=pause");
        row("stop the music", "media", "action=pause");
        row("next song", "media", "action=next");
        row("skip", "media", "action=next");
        row("skip this track", "media", "action=next");
        row("previous track", "media", "action=previous");
        row("go back a song", "media", "action=previous");
        row("resume the music", "media", "action=play");
        row("play Blue in Green", "media", "action=play;query=Blue in Green");

        // search
        row("search the web for pizza near me", "search", "query=pizza near me");
        row("search for best hiking boots", "search", "query=best hiking boots");
        row("look up how tall is mount everest", "search", "query=how tall is mount everest");
        row("google the capital of france", "search", "query=the capital of france");
        row("hey vera search the internet for cheap flights", "search", "query=cheap flights");

        // help, chat, dismiss, misc
        row("what can you do", "help");
        row("help", "help");
        row("what can I say", "help");
        row("who are you", "help");
        row("thank you", "chat", "what=thanks");
        row("thanks", "chat", "what=thanks");
        row("hello vera", "chat", "what=greeting");
        row("good morning", "chat", "what=greeting");
        row("never mind", "cancel");
        row("cancel", "cancel");
        row("stop", "cancel");
        row("forget it", "cancel");
        row("go home", "home");
        row("lock the phone", "lock");

        // negatives: no intent we know
        row("", "unknown");
        row("um", "unknown");
        row("the quick brown fox jumps over the lazy dog", "unknown");
        row("what is the meaning of life", "unknown");
        row("sing me a song", "unknown");
        row("tell me a joke", "unknown");
        row("how old is the moon", "unknown");
        row("wifi", "unknown");
        row("bluetooth", "unknown");
        row("order a pizza", "unknown");
        row("remind me to buy milk", "unknown");
        row("what is two plus two", "unknown");
    }

    void parse()
    {
        QFETCH(QString, phrase);
        QFETCH(QString, intent);
        QFETCH(QString, expect);
        const QVariantMap m = VoiceIntents::instance()->parse(phrase);
        QCOMPARE(m.value(QStringLiteral("intent")).toString(), intent);
        for (const QString &kv : expect.split(QLatin1Char(';'), Qt::SkipEmptyParts)) {
            const int eq = kv.indexOf(QLatin1Char('='));
            const QString k = kv.left(eq), want = kv.mid(eq + 1);
            QVERIFY2(m.contains(k), qPrintable(QStringLiteral("slot %1 missing in %2").arg(k, QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(m)).toJson(QJsonDocument::Compact)))));
            QCOMPARE(slot(m, k).toLower(), want.toLower());
        }
    }

    // ------------------------------------------------------------------ compound requests
    void compound()
    {
        VoiceIntents *v = VoiceIntents::instance();
        auto names = [&](const QString &t) {
            QStringList n;
            for (const QVariant &p : v->parseCompound(t))
                n << p.toMap().value(QStringLiteral("intent")).toString();
            return n.join(QLatin1Char(','));
        };
        QCOMPARE(names(QStringLiteral("turn off bluetooth and turn on wifi")), QStringLiteral("toggle,toggle"));
        const QVariantList two = v->parseCompound(QStringLiteral("turn off bluetooth and then turn on wifi"));
        QCOMPARE(two.at(0).toMap().value(QStringLiteral("target")).toString(), QStringLiteral("bluetooth"));
        QCOMPARE(two.at(0).toMap().value(QStringLiteral("on")).toBool(), false);
        QCOMPARE(two.at(1).toMap().value(QStringLiteral("target")).toString(), QStringLiteral("wifi"));
        QCOMPARE(two.at(1).toMap().value(QStringLiteral("on")).toBool(), true);
        QCOMPARE(names(QStringLiteral("set a timer for 5 minutes, and then turn up the volume")), QStringLiteral("timer,level"));
        QCOMPARE(names(QStringLiteral("open the camera then turn on the flashlight and set a timer for 3 minutes")), QStringLiteral("open,toggle,timer"));
        // at most three parts
        QCOMPARE(v->parseCompound(QStringLiteral("turn on wifi and turn on bluetooth and turn on dnd and turn on dark mode")).size(), 3);
        // durations and message bodies are not split
        QCOMPARE(names(QStringLiteral("set a timer for an hour and a half")), QStringLiteral("timer"));
        QCOMPARE(v->parseCompound(QStringLiteral("set a timer for an hour and a half")).first().toMap().value(QStringLiteral("seconds")).toInt(), 5400);
        QCOMPARE(names(QStringLiteral("set a timer for 5 minutes and 30 seconds")), QStringLiteral("timer"));
        QVERIFY(!v->parseCompound(QStringLiteral("set a timer for 5 minutes and 30 seconds")).first().toMap().value(QStringLiteral("partial")).toBool());
        QCOMPARE(names(QStringLiteral("text mom saying I'll be late and call you tomorrow")), QStringLiteral("text"));
        QCOMPARE(v->parseCompound(QStringLiteral("text mom saying a and b")).size(), 1);
        QCOMPARE(names(QStringLiteral("search the web for salt and pepper")), QStringLiteral("search"));
        // a part we do not understand: only the first is done, and the caller is told
        const QVariantList part = v->parseCompound(QStringLiteral("turn on the flashlight and sing me a song"));
        QCOMPARE(part.size(), 1);
        QVERIFY(part.first().toMap().value(QStringLiteral("partial")).toBool());
        QVERIFY(!v->parseCompound(QStringLiteral("turn on the flashlight")).first().toMap().value(QStringLiteral("partial")).toBool());
    }

    // ------------------------------------------------------------------ follow-up answers
    void answers()
    {
        VoiceIntents *v = VoiceIntents::instance();
        QCOMPARE(v->parseAnswer(QStringLiteral("contact"), QStringLiteral("it's Ada")).value(QStringLiteral("contact")).toString(), QStringLiteral("ada"));
        QCOMPARE(v->parseAnswer(QStringLiteral("contact"), QStringLiteral("call my mom")).value(QStringLiteral("contact")).toString(), QStringLiteral("mom"));
        QCOMPARE(v->parseAnswer(QStringLiteral("contact"), QStringLiteral("5 5 5 0 1 0 0")).value(QStringLiteral("number")).toString(), QStringLiteral("5550100"));
        QVERIFY(!v->parseAnswer(QStringLiteral("contact"), QString()).value(QStringLiteral("ok")).toBool());
        QCOMPARE(v->parseAnswer(QStringLiteral("duration"), QStringLiteral("ten minutes")).value(QStringLiteral("seconds")).toInt(), 600);
        QCOMPARE(v->parseAnswer(QStringLiteral("duration"), QStringLiteral("five")).value(QStringLiteral("seconds")).toInt(), 300);
        QVERIFY(!v->parseAnswer(QStringLiteral("duration"), QStringLiteral("banana")).value(QStringLiteral("ok")).toBool());
        const QVariantMap t = v->parseAnswer(QStringLiteral("time"), QStringLiteral("seven fifteen pm"));
        QCOMPARE(t.value(QStringLiteral("hour")).toInt(), 19);
        QCOMPARE(t.value(QStringLiteral("minute")).toInt(), 15);
        QCOMPARE(v->parseAnswer(QStringLiteral("time"), QStringLiteral("6")).value(QStringLiteral("hour")).toInt(), 6);
        QVERIFY(!v->parseAnswer(QStringLiteral("time"), QStringLiteral("6")).value(QStringLiteral("ambiguous")).toBool());
        QCOMPARE(v->parseAnswer(QStringLiteral("message"), QStringLiteral("say I am running late")).value(QStringLiteral("message")).toString(),
                 QStringLiteral("I am running late"));
    }

    // ------------------------------------------------------------------ fuzzy names
    void similarity_data()
    {
        QTest::addColumn<QString>("a");
        QTest::addColumn<QString>("b");
        QTest::addColumn<bool>("close");
        QTest::newRow("calender") << "calender" << "Calendar" << true;
        QTest::newRow("fone") << "fone" << "Phone" << true;
        QTest::newRow("camara") << "camara" << "Camera" << true;
        QTest::newRow("setings") << "setings" << "Settings" << true;
        QTest::newRow("brouser") << "brouser" << "Browser" << true;
        QTest::newRow("mesages") << "mesages" << "Messages" << true;
        QTest::newRow("calculater") << "calculater" << "Calculator" << true;
        QTest::newRow("ada") << "ada" << "Ada Brandt" << true;
        QTest::newRow("brandt") << "brandt" << "Ada Brandt" << true;
        QTest::newRow("sam") << "sam" << "Sam Okafor" << true;
        QTest::newRow("exact") << "Mom" << "mom" << true;
        QTest::newRow("camera/calendar") << "camera" << "Calendar" << false;
        QTest::newRow("music/messages") << "music" << "Messages" << false;
        QTest::newRow("phone/photos") << "phone" << "Photos" << false;
        QTest::newRow("clock/calculator") << "clock" << "Calculator" << false;
        QTest::newRow("notes/contacts") << "notes" << "Contacts" << false;
        QTest::newRow("mom/dad") << "mom" << "dad" << false;
    }
    void similarity()
    {
        QFETCH(QString, a);
        QFETCH(QString, b);
        QFETCH(bool, close);
        const qreal s = VoiceIntents::instance()->similarity(a, b);
        if (close)
            QVERIFY2(s >= 0.78, qPrintable(QString::number(s)));
        else
            QVERIFY2(s < 0.78, qPrintable(QString::number(s)));
    }

    void bestMatch()
    {
        VoiceIntents *v = VoiceIntents::instance();
        const QStringList names = {QStringLiteral("Phone"), QStringLiteral("Photos"), QStringLiteral("Camera|Photo Capture"), QStringLiteral("Clock")};
        QCOMPARE(v->bestMatch(QStringLiteral("camra"), names).value(QStringLiteral("index")).toInt(), 2);
        QCOMPARE(v->bestMatch(QStringLiteral("photo capture"), names).value(QStringLiteral("index")).toInt(), 2);
        QCOMPARE(v->bestMatch(QStringLiteral("clok"), names).value(QStringLiteral("index")).toInt(), 3);
        QCOMPARE(v->bestMatch(QStringLiteral("zzzz"), names).value(QStringLiteral("index")).toInt(), -1);
    }

    void normalizeWorks()
    {
        VoiceIntents *v = VoiceIntents::instance();
        QCOMPARE(v->normalize(QStringLiteral("Hey Vera, could you PLEASE turn on the Blue-tooth?")), QStringLiteral("turn on the bluetooth"));
        QCOMPARE(v->normalize(QStringLiteral("set a timer for twenty five minutes")), QStringLiteral("set a timer for 25 minutes"));
        QCOMPARE(VoiceIntents::parseDuration(QStringLiteral("an hour and a half")), 5400);
    }
};

QTEST_APPLESS_MAIN(TestVoiceIntents)
#include "tst_voiceintents.moc"
