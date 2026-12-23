// Behaviour checks for the lyrics backend, ported alongside the code. Each block names
// the ytm-rs function it pins down; fixtures are the upstream project's own where they
// exist (NetEase matching, for instance).

#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qtest.h>
#include <qfile.h>
#include <qstandardpaths.h>
#include <qtemporarydir.h>

#include "lyriccapability.hpp"
#include "lyricscache.hpp"
#include "lyricsfetch.hpp"
#include "lyricsmodel.hpp"
#include "lyricsparsers.hpp"
#include "lyricsprefs.hpp"
#include "lyricstranslate.hpp"

using namespace caelestia::shell::services;
using Qt::StringLiterals::operator""_s;

class TestLyrics : public QObject {
    Q_OBJECT

private slots:
    // ---- times, credits, model
    void lrcTimeParsesMinutesAndHours();
    void ttmlTimeParsesUnits();
    void creditLinesAreDetected();
    void writersAreCollected();
    void deriveSyncSeesWordTiming();
    void sourceUpsertNeverDowngradesSync();
    void insertInstrumentalsMarksLongGaps();
    void toLrcWritesStampedLines();

    // ---- LRC
    void lrcParsesWordsAndBackgroundVocals();
    void lrcSkipsCreditLines();
    void lrcAppliesTheOffsetTag();
    void lrcCollectsSongwriters();

    // ---- QRC
    void qrcParsesSyllables();
    void qrcTakesSingers();
    void qrcDropsTheTitleLine();

    // ---- TTML
    void ttmlParsesAgentsBackgroundAndExtras();
    void ttmlHandlesUnboundPrefixes();

    // ---- YRC / plain
    void yrcParsesWords();
    void plainIsOneLineEach();
    void ytmSessionIsUnescaped();
    void ytmSessionReadsTheRealFile();

    // ---- Better Lyrics stream
    void streamReadsEveryProvider();
    void streamCleanNeedsAnAnswer();
    void streamMetadataUpdatesTheContext();

    // ---- NetEase
    void neteaseMatchesTitleArtistAndLength();
    void neteaseMatchesSlowedReleases();
    void neteaseMatchesChineseNames();
    void neteaseAttachesTranslationsByTimestamp();
    void neteaseWordLinesGetLineExtras();

    // ---- LRCLib
    void lrclibPicksTheNearestSheet();
    void lrclibOriginalRetimesASpeedEdit();

    // ---- prefs
    void orderMergesNewProvidersByNeighbour();
    void orderStringRoundTrips();
    void chooseHonoursThePin();
    void offsetAddsGlobalSongAndTrim();
    void shippedTranslationMatchesTheBaseLanguage();

    // ---- cache
    void cacheRoundTripsEveryField();
    void cacheServesANegativeEntry();
    void cacheNeverOverwritesValidLyricsWithNegative();
    void cachePreservesWordSyncWhenStoringLineSync();

    // ---- translation helpers
    void scriptDetection();
    void nonLatinSeesCjk();
    void romanizationLanguagePrefersTheScript();

    // ---- capability checker
    void capabilityInitialLineThenWordUpgrade();
    void capabilityInitialLineThenSyllableUpgrade();
    void capabilityExhaustedWhenNoProviderBetter();
    void capabilityTemporaryFailureRetriesBounded();
    void capabilityNewTrackInvalidatesOldProbe();
    void capabilityCachedLineStillProbesRemote();
    void capabilityMultipleGranularities();
    void capabilityMetadataChangeMarksEvidenceStale();
};

// ------------------------------------------------------------------ helpers

namespace {

[[nodiscard]] QJsonObject obj(const char* json) {
    return QJsonDocument::fromJson(QByteArray(json)).object();
}

[[nodiscard]] QString firstText(const QVector<LyricLine>& lines) {
    for (const auto& l : lines) {
        if (!l.instrumental) {
            return l.text;
        }
    }
    return {};
}

[[nodiscard]] qsizetype sungCount(const QVector<LyricLine>& lines) {
    return std::count_if(lines.begin(), lines.end(),
        [](const LyricLine& l) { return !l.instrumental && !l.text.trimmed().isEmpty(); });
}

} // namespace

// ------------------------------------------------------------------ times

void TestLyrics::lrcTimeParsesMinutesAndHours() {
    QCOMPARE(lrcTime(u"01:02.50"_s), 62500.0);
    QCOMPARE(lrcTime(u"1:02:03.00"_s), 3723000.0);
    QCOMPARE(lrcTime(u"90"_s), 90000.0);
}

void TestLyrics::ttmlTimeParsesUnits() {
    QCOMPARE(ttmlTime(u"1.5s"_s), 1500.0);
    QCOMPARE(ttmlTime(u"250ms"_s), 250.0);
    QCOMPARE(ttmlTime(u"2m"_s), 120000.0);
    QCOMPARE(ttmlTime(u"0:01.500"_s), 1500.0);
}

void TestLyrics::creditLinesAreDetected() {
    QVERIFY(isCreditLine(u"作词: Someone"_s));
    QVERIFY(isCreditLine(u"Lyrics by: Someone"_s));
    QVERIFY(isCreditLine(u"编曲：Other"_s));
    QVERIFY(!isCreditLine(u"Hello: world"_s));
    QVERIFY(!isCreditLine(u"Not a credit"_s));
}

void TestLyrics::writersAreCollected() {
    QCOMPARE(writersOn(u"作词: A/B"_s), (QStringList { u"A"_s, u"B"_s }));
    QVERIFY(writersOn(u"Producer: X"_s).isEmpty());
}

void TestLyrics::deriveSyncSeesWordTiming() {
    QVector<LyricLine> lines(2);
    lines[0].time = 1.0;
    lines[1].time = 2.0;
    QCOMPARE(deriveSync(lines), LyricSync::Line);

    LyricSyllable s;
    s.start = 1.0;
    s.end = 1.4;
    lines[0].words.append(s);
    QCOMPARE(deriveSync(lines), LyricSync::Word);

    QVector<LyricLine> quiet(2);
    QCOMPARE(deriveSync(quiet), LyricSync::Unsynced);
}

void TestLyrics::sourceUpsertNeverDowngradesSync() {
    auto make = [](LyricProvider provider, LyricSync sync, const char* text) {
        LyricSource s;
        s.provider = provider;
        s.sync = sync;
        LyricLine l;
        l.time = 1.0;
        l.text = QString::fromUtf8(text);
        s.lines.append(l);
        return s;
    };

    QVector<LyricSource> pool;
    upsertSource(pool, make(LyricProvider::LrclibSynced, LyricSync::Word, "word"));
    // A later line-only response for the same provider must not replace word timing.
    upsertSource(pool, make(LyricProvider::LrclibSynced, LyricSync::Line, "line"));
    QCOMPARE(pool.size(), qsizetype(1));
    QCOMPARE(pool.first().sync, LyricSync::Word);
    QCOMPARE(pool.first().lines.first().text, u"word"_s);

    // A finer answer replaces it; another provider still coexists.
    upsertSource(pool, make(LyricProvider::LrclibSynced, LyricSync::Syllable, "syllable"));
    upsertSource(pool, make(LyricProvider::BLyricsSynced, LyricSync::Line, "other"));
    QCOMPARE(pool.size(), qsizetype(2));
    QCOMPARE(pool.first().sync, LyricSync::Syllable);
    QCOMPARE(pool.first().lines.first().text, u"syllable"_s);
}

void TestLyrics::insertInstrumentalsMarksLongGaps() {
    QVector<LyricLine> lines(2);
    lines[0].time = 10.0;
    lines[0].endTime = 12.0;
    lines[0].text = u"One"_s;
    lines[1].time = 30.0;
    lines[1].endTime = 32.0;
    lines[1].text = u"Two"_s;

    const auto out = insertInstrumentals(lines, 45.0);
    QCOMPARE(out.size(), qsizetype(5));
    QVERIFY(out[0].instrumental);
    QCOMPARE(out[0].time, 0.0);
    QCOMPARE(out[0].endTime, 10.0);
    QVERIFY(out[2].instrumental);
    QCOMPARE(out[2].time, 12.0);
    QCOMPARE(out[2].endTime, 30.0);
    QCOMPARE(out[3].text, u"Two"_s);
    QVERIFY(out[4].instrumental);
    QCOMPARE(out[4].time, 32.0);
    QCOMPARE(out[4].endTime, 45.0);
}

void TestLyrics::toLrcWritesStampedLines() {
    LyricSource s;
    s.sync = LyricSync::Line;
    LyricLine l;
    l.time = 1.0;
    l.endTime = 3.0;
    l.text = u"Hello"_s;
    s.lines.append(l);
    QCOMPARE(toLrc(s, 0.0), u"[00:01.00]Hello\n[00:03.00]"_s);
    QCOMPARE(toLrc(s, 0.5), u"[00:01.50]Hello\n[00:03.50]"_s);
}

// ------------------------------------------------------------------ LRC

void TestLyrics::lrcParsesWordsAndBackgroundVocals() {
    const auto lines = parseLrc(
        u"[00:01.00]<00:01.00>Hel<00:01.50>lo [bg:Background]"_s, 10.0);
    QCOMPARE(sungCount(lines), qsizetype(1));
    const auto& l = lines.last();
    QCOMPARE(l.text, u"Hello"_s);
    QCOMPARE(l.bgText, u"Background"_s);
    QCOMPARE(l.words.size(), qsizetype(2));
    QCOMPARE(l.words.at(0).text, u"Hel"_s);
    QCOMPARE(l.words.at(1).start, 1.5);
    QCOMPARE(l.bgWords.size(), qsizetype(1));
}

void TestLyrics::lrcSkipsCreditLines() {
    const auto lines = parseLrc(u"[00:01.00]作词: Someone\n[00:02.00]Sing"_s, 10.0);
    QCOMPARE(sungCount(lines), qsizetype(1));
    QCOMPARE(firstText(lines), u"Sing"_s);
}

void TestLyrics::lrcAppliesTheOffsetTag() {
    const auto lines = parseLrc(u"[offset:+500]\n[00:02.00]Late"_s, 10.0);
    QCOMPARE(firstText(lines), u"Late"_s);
    qreal at = -1.0;
    for (const auto& l : lines) {
        if (!l.instrumental) {
            at = l.time;
        }
    }
    QCOMPARE(at, 1.5);
}

void TestLyrics::lrcCollectsSongwriters() {
    QCOMPARE(lrcSongwriters(u"[au:One/Two]\n[00:01.00]Hi"_s),
        (QStringList { u"One"_s, u"Two"_s }));
    QCOMPARE(lrcSongwriters(u"[00:01.00]作词: A\n[00:02.00]Hi"_s), QStringList { u"A"_s });
}

// ------------------------------------------------------------------ QRC

void TestLyrics::qrcParsesSyllables() {
    const auto lines = parseQrc(u"[1000,2000](1000,500)Hel(1500,500)lo"_s, 10.0,
        u"Song"_s, u"Artist"_s);
    QCOMPARE(sungCount(lines), qsizetype(1));
    const auto& l = *std::ranges::find_if(lines, [](const LyricLine& x) { return !x.instrumental; });
    QCOMPARE(l.text, u"Hello"_s);
    QCOMPARE(l.words.size(), qsizetype(2));
    QCOMPARE(l.time, 1.0);
    QCOMPARE(l.endTime, 3.0);
    QCOMPARE(deriveSync(lines), LyricSync::Word);
}

void TestLyrics::qrcTakesSingers() {
    const auto lines = parseQrc(
        u"[1000,2000]A: Hel(1000,400)lo(1400,600)\n[3000,2000](3000,400)Hi"_s, 10.0,
        u"Song"_s, u"Artist"_s);
    QCOMPARE(sungCount(lines), qsizetype(2));
    QVERIFY(!lines.at(0).agent.isEmpty());
}

void TestLyrics::qrcDropsTheTitleLine() {
    // A first line that only names the song and artist is not a lyric.
    const auto lines = parseQrc(
        u"[0,3000](0,1500)My Song - Artist(1500,1500)\n[4000,2000](4000,1000)Real lyric"_s,
        10.0, u"My Song"_s, u"Artist"_s);
    QCOMPARE(sungCount(lines), qsizetype(1));
    QCOMPARE(firstText(lines), u"Real lyric"_s);
}

// ------------------------------------------------------------------ TTML

void TestLyrics::ttmlParsesAgentsBackgroundAndExtras() {
    const QString xml = uR"(<?xml version="1.0" encoding="UTF-8"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xml:lang="ja">
 <head><metadata>
  <ttm:agent xml:id="v1" type="person"/>
  <iTunesMetadata>
   <translations><translation xml:lang="en"><text for="L1">Hello there</text></translation></translations>
   <transliterations><transliteration><text for="L1">konnichiwa</text></transliteration></transliterations>
   <songwriters><songwriter>Writer One</songwriter></songwriters>
  </iTunesMetadata>
 </metadata></head>
 <body dur="20s"><div>
  <p begin="1s" end="4s" ttm:agent="v1" itunes:key="L1"><span begin="1s" end="2s">こん</span><span begin="2s" end="3s">にちは</span><span ttm:role="x-bg"><span begin="3s" end="4s">(ah)</span></span></p>
 </div></body>
</tt>)"_s;

    const TtmlResult t = parseTtml(xml, 20.0);
    QVERIFY(t.wordSynced);
    QCOMPARE(t.language, u"ja"_s);
    QCOMPARE(t.songwriters, QStringList { u"Writer One"_s });
    QCOMPARE(sungCount(t.lines), qsizetype(1));

    const auto& l = *std::ranges::find_if(t.lines, [](const LyricLine& x) { return !x.instrumental; });
    QCOMPARE(l.text, u"こんにちは"_s);
    QCOMPARE(l.words.size(), qsizetype(2));
    QCOMPARE(l.agent, u"v1"_s);
    QCOMPARE(l.translations.value(u"en"_s), u"Hello there"_s);
    QCOMPARE(l.romanization, u"konnichiwa"_s);
    QVERIFY(!l.bgText.isEmpty());
}

void TestLyrics::ttmlHandlesUnboundPrefixes() {
    // `ttm:` used without a declaration is not well-formed XML; the parser binds it.
    const QString xml = uR"(<tt xmlns="http://www.w3.org/ns/ttml">
 <body dur="5s"><div><p begin="1s" end="2s" ttm:agent="v1">Hi</p></div></body></tt>)"_s;
    const TtmlResult t = parseTtml(xml, 5.0);
    QCOMPARE(sungCount(t.lines), qsizetype(1));
    QCOMPARE(firstText(t.lines), u"Hi"_s);
}

// ------------------------------------------------------------------ YRC

void TestLyrics::yrcParsesWords() {
    const auto lines = parseYrc(u"[1000,2000](1000,500,0)He(1500,500,0)llo"_s, 10.0);
    QCOMPARE(sungCount(lines), qsizetype(1));
    const auto& l = *std::ranges::find_if(lines, [](const LyricLine& x) { return !x.instrumental; });
    QCOMPARE(l.text, u"Hello"_s);
    QCOMPARE(l.words.size(), qsizetype(2));
    QCOMPARE(l.words.at(1).start, 1.5);
}

void TestLyrics::ytmSessionIsUnescaped() {
    // The shape ytm-rs writes: the session is a JSON string whose quotes are escaped,
    // and whose backslashes RON escapes a second time.
    const QString payload = QStringLiteral(
        R"J({"queue":[{"id":"HBqH4uJS0PU","title":"Magnetic"},{"id":"OFDTqxlgWOw","title":"Cupid (Twin Version)"}],"index":1})J");
    QString step = payload;
    step.replace(QStringLiteral("\""), QStringLiteral("\\\""));
    // The real file keeps the key quoted as well.
    const QString ron = QStringLiteral("{ \"session\": \"") + step + QStringLiteral("\" }");

    const QString json = ytmSessionJson(ron);
    QVERIFY(json.startsWith(QStringLiteral("{\"queue\"")));

    const auto queue = ytmQueue(json);
    QCOMPARE(queue.size(), qsizetype(2));
    QCOMPARE(queue.at(0).first, u"HBqH4uJS0PU"_s);
    QCOMPARE(queue.at(0).second, u"Magnetic"_s);
    QCOMPARE(queue.at(1).second, u"Cupid (Twin Version)"_s);
    QCOMPARE(ytmQueueIndex(json), 1);
    QCOMPARE(ytmQueueIndex(u"{}"_s), -1);
}

void TestLyrics::ytmSessionReadsTheRealFile() {
    const QString path = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/ytm-rs/app.ron");
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        QSKIP("ytm-rs is not installed");
    }
    const QString json = ytmSessionJson(QString::fromUtf8(f.readAll()));
    QVERIFY2(!json.isEmpty(), "the session value was not found");
    QVERIFY2(json.startsWith(QStringLiteral("{\"queue\"")), qPrintable(json.left(40)));
    QVERIFY(ytmQueue(json).size() > 1);
    QVERIFY(ytmQueueIndex(json) >= 0);
}

void TestLyrics::plainIsOneLineEach() {
    const auto lines = parsePlain(u"a\nb\nc"_s);
    QCOMPARE(lines.size(), qsizetype(3));
    QCOMPARE(lines.at(1).text, u"b"_s);
}

// ------------------------------------------------------------------ stream

void TestLyrics::streamReadsEveryProvider() {
    const QString body
        = u"event: metadata\ndata: {\"duration\":\"20\",\"song\":\"S\",\"artist\":\"A\"}\n\n"
          "event: provider\ndata: {\"provider\":\"qq\",\"results\":{\"lyrics\":\"{\\\"lyrics\\\":\\\""
          "[1000,2000](1000,500,0)Hi\\\"}\"}}\n\n"
          "event: provider\ndata: {\"provider\":\"lrclib\",\"results\":{\"synced\":\"[00:01.00]Lrc "
          "line\",\"plain\":\"Plain line\"}}\n\n"
          "event: provider\ndata: {\"provider\":\"kugou\",\"results\":{\"lyrics\":\"{\\\"lyrics\\\":\\\""
          "[00:02.00]Kugou line\\\"}\"}}\n\n"
          "event: done\ndata: [DONE]\n\n"_s;

    StreamContext ctx;
    ctx.title = u"Title"_s;
    ctx.artist = u"Artist"_s;
    ctx.durationSecs = 20.0;
    const auto sources = sourcesFromStream(body, &ctx);
    QVERIFY(streamClean(body));

    QStringList providers;
    for (const auto& s : sources) {
        providers.append(providerKey(s.provider));
    }
    QVERIFY(providers.contains(u"portato-richsynced"_s));
    QVERIFY(providers.contains(u"lrclib-synced"_s));
    QVERIFY(providers.contains(u"lrclib-plain"_s));
    QVERIFY(providers.contains(u"legato-synced"_s));
    QCOMPARE(ctx.durationSecs, 20.0);
}

void TestLyrics::streamCleanNeedsAnAnswer() {
    QVERIFY(!streamClean(u"event: provider\ndata: {}\n\n"_s));
    QVERIFY(streamClean(u"event: metadata\ndata: {}\n\n"_s));
    QVERIFY(!streamClean(u"event: metadata\ndata: {}\n\nevent: error\ndata: {\"error\":\"x\"}\n\n"_s));
}

void TestLyrics::streamMetadataUpdatesTheContext() {
    StreamContext ctx;
    ctx.durationSecs = 10.0;
    sourcesFromStream(
        u"event: metadata\ndata: {\"duration\":\"/150\",\"song\":\"New\",\"artist\":\"Band\"}\n\n"_s,
        &ctx);
    QCOMPARE(ctx.durationSecs, 10.0); // not a number: kept
    QCOMPARE(ctx.title, u"New"_s);
    QCOMPARE(ctx.artist, u"Band"_s);
    sourcesFromStream(u"event: metadata\ndata: {\"duration\":300}\n\n"_s, &ctx);
    QCOMPARE(ctx.durationSecs, 300.0);
}

// ------------------------------------------------------------------ NetEase

void TestLyrics::neteaseMatchesTitleArtistAndLength() {
    const QJsonArray found = QJsonDocument::fromJson(R"JSON([
        {"name":"Song","artists":[{"name":"Cover Artist"}],"duration":180000,"id":1},
        {"name":"Song (Live)","artists":[{"name":"Artist"}],"duration":180000,"id":2},
        {"name":"Song","artists":[{"name":"Artist"}],"duration":189000,"id":3},
        {"name":"Ｓｏｎｇ","artists":[{"name":"Artist"}],"duration":181000,"id":4}
    ])JSON").array();

    QCOMPARE(neteaseMatches(found, u"Song"_s, u"artist"_s, 180.0).first(), qint64(4));
    QVERIFY(neteaseMatches(found, u"Song"_s, u"Al"_s, 180.0).isEmpty());
}

void TestLyrics::neteaseMatchesSlowedReleases() {
    const QJsonArray found = QJsonDocument::fromJson(R"JSON([
        {"name":"Apple Vines","ar":[{"name":"The Autocollants"}],"dt":159386,"id":1},
        {"name":"Apple Vines (Slowed Down)","ar":[{"name":"The Autocollants"}],"dt":167775,"id":2},
        {"name":"Apple Vines (Sped Up)","ar":[{"name":"The Autocollants"}],"dt":144896,"id":3}
    ])JSON").array();

    QCOMPARE(neteaseMatches(found, u"Apple Vines (Slowed Down)"_s, u"The Autocollants"_s, 167.0)
                 .first(),
        qint64(2));
    QCOMPARE(neteaseMatches(found, u"Apple Vines (Slowed)"_s, u"The Autocollants"_s, 168.0).first(),
        qint64(2));
    QCOMPARE(neteaseMatches(found, u"Apple Vines (Speed Up)"_s, u"The Autocollants"_s, 145.0).first(),
        qint64(3));
    QCOMPARE(neteaseMatches(found, u"Apple Vines"_s, u"The Autocollants"_s, 159.0).first(),
        qint64(1));
    // Only the original there: a slowed version doesn't take it.
    const QJsonArray onlyFirst = QJsonDocument::fromJson(R"JSON([
        {"name":"Apple Vines","ar":[{"name":"The Autocollants"}],"dt":159386,"id":1}
    ])JSON").array();
    QVERIFY(neteaseMatches(onlyFirst, u"Apple Vines (Slowed Down)"_s, u"The Autocollants"_s, 160.0)
            .isEmpty());
}

void TestLyrics::neteaseMatchesChineseNames() {
    const QJsonArray found = QJsonDocument::fromJson(R"JSON([
        {"name":"晴天","tns":["Sunny Day"],"ar":[{"name":"周杰伦","alias":["Jay Chou"]}],"dt":269000,"id":1},
        {"name":"晴天 (Live)","ar":[{"name":"周杰伦","alias":["Jay Chou"]}],"dt":270000,"id":2}
    ])JSON").array();

    QCOMPARE(neteaseMatches(found, u"Sunny Day"_s, u"Jay Chou"_s, 269.5).first(), qint64(1));
    QCOMPARE(neteaseMatches(found, u"晴天"_s, u"周杰伦"_s, 269.5).first(), qint64(1));
    QCOMPARE(neteaseMatches(found, u"晴天 (Sunny Day)"_s, u"Jay Chou"_s, 269.5).first(), qint64(1));
    QCOMPARE(neteaseMatches(found, u"晴天 (Live)"_s, u"Jay Chou"_s, 270.0).first(), qint64(2));
    QVERIFY(neteaseMatches(found, u"晴天"_s, u"Someone Else"_s, 271.0).isEmpty());
}

void TestLyrics::neteaseAttachesTranslationsByTimestamp() {
    const QJsonObject doc = obj(R"({
        "lrc": {"lyric": "{\"t\":0,\"c\":[{\"tx\":\"作词: \"},{\"tx\":\"Writer\"}]}\n[00:01.00]First\n[00:02.00]Second\n[00:03.00]Third"},
        "tlyric": {"lyric": "[by:someone]\n[00:01.02]第一\n[00:03.00]第三"},
        "romalrc": {"lyric": "[00:02.00]sekando"}
    })");

    const auto got = sourcesFromNetease(doc, 5.0);
    QCOMPARE(got.size(), qsizetype(1));
    QCOMPARE(got.first().provider, LyricProvider::NeteaseSynced);
    QCOMPARE(got.first().songwriters, QStringList { u"Writer"_s });

    const auto& lines = got.first().lines;
    QCOMPARE(sungCount(lines), qsizetype(3));
    QCOMPARE(lines.at(0).translations.value(u"zh-Hans"_s), u"第一"_s);
    QVERIFY(lines.at(1).translations.isEmpty());
    QCOMPARE(lines.at(1).romanization, u"sekando"_s);
    QCOMPARE(lines.at(2).translations.value(u"zh-Hans"_s), u"第三"_s);
}

void TestLyrics::neteaseWordLinesGetLineExtras() {
    const QJsonObject doc = obj(R"JSON({
        "lrc": {"lyric": "[00:01.00]Hello world\n[00:03.00]版权管理方：Somebody\n[00:04.00]Again"},
        "yrc": {"lyric": "{\"t\":0,\"c\":[{\"tx\":\"作曲: \"},{\"tx\":\"Writer\"}]}\n[0,0](0,0,0) 作词 : Writer\n[1100,1500](1100,600,0)Hello (1700,900,0)world\n[4050,800](4050,800,0)(Again)"},
        "tlyric": {"lyric": "[00:01.00]你好世界\n[00:04.00]再一次"}
    })JSON");

    const auto got = sourcesFromNetease(doc, 6.0);
    QCOMPARE(got.size(), qsizetype(2));
    QCOMPARE(got.at(0).provider, LyricProvider::NeteaseWord);
    QCOMPARE(got.at(0).sync, LyricSync::Word);
    QCOMPARE(got.at(0).songwriters, QStringList { u"Writer"_s });
    QCOMPARE(got.at(1).provider, LyricProvider::NeteaseSynced);

    const auto& words = got.at(0).lines;
    QCOMPARE(sungCount(words), qsizetype(2));
    QCOMPARE(words.at(0).translations.value(u"zh-Hans"_s), u"你好世界"_s);
    QCOMPARE(words.at(1).translations.value(u"zh-Hans"_s), u"再一次"_s);
}

// ------------------------------------------------------------------ LRCLib

void TestLyrics::lrclibPicksTheNearestSheet() {
    const QJsonArray hits = QJsonDocument::fromJson(R"JSON([
        {"id":1,"duration":200.0,"instrumental":false,"syncedLyrics":"[00:01.00]Far away","plainLyrics":""},
        {"id":2,"duration":180.4,"instrumental":false,"syncedLyrics":"[00:01.00]Close","plainLyrics":"Close plain"},
        {"id":3,"duration":180.0,"instrumental":true,"syncedLyrics":"[00:01.00]Instrumental","plainLyrics":""}
    ])JSON").array();

    const auto sources = sourcesFromLrclib(hits, 180.0);
    QCOMPARE(sources.size(), qsizetype(2));
    QCOMPARE(firstText(sources.at(0).lines), u"Close"_s);
    QCOMPARE(sources.at(1).lines.first().text, u"Close plain"_s);
}

void TestLyrics::lrclibOriginalRetimesASpeedEdit() {
    QCOMPARE(originalTitleOf(u"Song (Slowed Down)"_s), u"Song"_s);
    QCOMPARE(originalTitleOf(u"Song - Nightcore"_s), u"Song"_s);
    QVERIFY(isSpeedEditedTitle(u"Song (Sped Up)"_s));
    QVERIFY(!isSpeedEditedTitle(u"Song (Live)"_s));

    const QJsonArray hits = QJsonDocument::fromJson(R"JSON([
        {"trackName":"Song","artistName":"Artist","duration":200.0,"instrumental":false,
         "syncedLyrics":"[00:10.00]Line\n[00:20.00]Two"}
    ])JSON").array();

    // 100 s edit of a 200 s song: everything halves.
    const auto sources = sourcesFromLrclibOriginal(hits, u"Song (Sped Up)"_s, u"Artist"_s, 100.0);
    QCOMPARE(sources.size(), qsizetype(1));
    QCOMPARE(sources.first().provider, LyricProvider::OriginalRetimed);
    qreal at = -1.0;
    for (const auto& l : sources.first().lines) {
        if (!l.instrumental && l.text == u"Line"_s) {
            at = l.time;
        }
    }
    QCOMPARE(at, 5.0);
}

// ------------------------------------------------------------------ prefs

void TestLyrics::orderMergesNewProvidersByNeighbour() {
    const auto order = LyricsPrefs::mergeOrder(QString());
    QCOMPARE(order.size(), allProviders().size());

    // Unknown sources in the stored string are dropped; missing ones come back on.
    const auto merged = LyricsPrefs::mergeOrder(u"lrclib-synced,d_unison-synced,not-a-source"_s);
    QCOMPARE(merged.size(), allProviders().size());
    QCOMPARE(merged.first().first, LyricProvider::LrclibSynced);
    QCOMPARE(merged.first().second, true);
    for (const auto& [p, on] : merged) {
        if (p == LyricProvider::UnisonSynced) {
            QVERIFY(!on);
        }
        if (providerIsNetease(p)) {
            QVERIFY(!on);
        }
    }
}

void TestLyrics::orderStringRoundTrips() {
    LyricsPrefs prefs;
    prefs.order = LyricsPrefs::mergeOrder(QString());
    prefs.setEnabled(LyricProvider::UnisonSynced, false);
    const QString stored = prefs.orderString();
    QVERIFY(stored.contains(u"d_unison-synced"_s));

    const auto again = LyricsPrefs::mergeOrder(stored);
    QCOMPARE(again.size(), prefs.order.size());
    QCOMPARE(again, prefs.order);
}

void TestLyrics::chooseHonoursThePin() {
    LyricSource a;
    a.provider = LyricProvider::UnisonSynced;
    a.sync = LyricSync::Line;
    a.lines = { LyricLine {} };
    a.lines[0].text = u"A"_s;
    LyricSource b;
    b.provider = LyricProvider::LrclibSynced;
    b.sync = LyricSync::Line;
    b.lines = { LyricLine {} };
    b.lines[0].text = u"B"_s;

    LyricsPrefs prefs;
    prefs.order = LyricsPrefs::mergeOrder(QString());
    const QVector<LyricSource> sources = { a, b };
    QCOMPARE(prefs.choose(u"vid"_s, sources), LyricProvider::UnisonSynced);

    prefs.pins.insert(u"vid"_s, LyricProvider::LrclibSynced);
    QCOMPARE(prefs.choose(u"vid"_s, sources), LyricProvider::LrclibSynced);

    // A pin to a source without lyrics falls through to the order.
    prefs.pins.insert(u"vid"_s, LyricProvider::PortatoRich);
    QCOMPARE(prefs.choose(u"vid"_s, sources), LyricProvider::UnisonSynced);
}

void TestLyrics::offsetAddsGlobalSongAndTrim() {
    LyricsPrefs prefs;
    prefs.globalOffset = 0.2;
    prefs.wordTrim = 0.05;
    prefs.lineTrim = -0.1;
    prefs.setSongOffset(u"vid"_s, LyricProvider::UnisonRich, 0.5);
    QCOMPARE(prefs.offset(u"vid"_s, LyricProvider::UnisonRich, true), 0.75);
    QCOMPARE(prefs.offset(u"vid"_s, LyricProvider::UnisonRich, false), 0.6);
    QCOMPARE(prefs.offset(u"other"_s, LyricProvider::UnisonRich, false), 0.1);
}

void TestLyrics::shippedTranslationMatchesTheBaseLanguage() {
    LyricLine l;
    l.translations.insert(u"pt-BR"_s, u"Olá"_s);
    QCOMPARE(shippedTranslation(l, u"pt"_s), u"Olá"_s);
    QCOMPARE(shippedTranslation(l, u"pt-BR"_s), u"Olá"_s);
    QVERIFY(shippedTranslation(l, u"en"_s).isEmpty());
}

// ------------------------------------------------------------------ cache

void TestLyrics::cacheRoundTripsEveryField() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());

    LyricSource s;
    s.provider = LyricProvider::UnisonRich;
    s.sync = LyricSync::Word;
    s.language = u"ja"_s;
    s.songwriters = { u"One"_s, u"Two"_s };
    s.hasCredit = true;
    s.credit.videoId = u"abcdefghijk"_s;
    s.credit.submitterName = u"Someone"_s;

    LyricLine l;
    l.time = 1.25;
    l.endTime = 2.5;
    l.text = u"Hello"_s;
    l.bgText = u"(bg)"_s;
    LyricSyllable syl;
    syl.start = 1.25;
    syl.end = 1.75;
    syl.text = u"Hel"_s;
    syl.trailingSpace = true;
    l.words.append(syl);
    l.bgWords.append(syl);
    l.translations.insert(u"en"_s, u"Hi"_s);
    l.romanization = u"haro"_s;
    l.agent = u"v1"_s;
    l.instrumental = false;
    s.lines.append(l);

    LyricsDiskCache cache(dir.path());
    cache.store(u"vid"_s, u"Title"_s, u"Artist"_s, 180.0, QString(), { s });

    QVector<LyricSource> out;
    bool negative = false;
    QVERIFY(cache.load(u"vid"_s, &out, &negative));
    QVERIFY(!negative);
    QCOMPARE(out.size(), qsizetype(1));
    QCOMPARE(out.first().provider, LyricProvider::UnisonRich);
    QCOMPARE(out.first().sync, LyricSync::Word);
    QCOMPARE(out.first().language, u"ja"_s);
    QCOMPARE(out.first().songwriters, s.songwriters);
    QVERIFY(out.first().hasCredit);
    QCOMPARE(out.first().credit.submitterName, u"Someone"_s);

    const auto& r = out.first().lines.first();
    QCOMPARE(r.time, 1.25);
    QCOMPARE(r.endTime, 2.5);
    QCOMPARE(r.text, u"Hello"_s);
    QCOMPARE(r.bgText, u"(bg)"_s);
    QCOMPARE(r.words.size(), qsizetype(1));
    QVERIFY(r.words.first().trailingSpace);
    QCOMPARE(r.translations.value(u"en"_s), u"Hi"_s);
    QCOMPARE(r.romanization, u"haro"_s);
    QCOMPARE(r.agent, u"v1"_s);
}

void TestLyrics::cacheServesANegativeEntry() {
    QTemporaryDir dir;
    LyricsDiskCache cache(dir.path());
    cache.store(u"none"_s, u"T"_s, u"A"_s, 100.0, QString(), {});

    QVector<LyricSource> out;
    bool negative = false;
    QVERIFY(cache.load(u"none"_s, &out, &negative));
    QVERIFY(negative);
    QVERIFY(out.isEmpty());
    QVERIFY(!cache.load(u"other"_s, &out, &negative));
}

void TestLyrics::cacheNeverOverwritesValidLyricsWithNegative() {
    QTemporaryDir dir;
    LyricsDiskCache cache(dir.path());

    LyricSource s;
    s.provider = LyricProvider::BLyricsRich;
    s.sync = LyricSync::Word;
    LyricLine l;
    l.time = 1.0;
    l.text = u"Word-synced line"_s;
    LyricSyllable syl;
    syl.start = 1.0;
    syl.end = 1.5;
    syl.text = u"Word"_s;
    l.words.append(syl);
    s.lines.append(l);

    // Initial valid store
    cache.store(u"track1"_s, u"Title"_s, u"Artist"_s, 180.0, QString(), { s });

    // Attempt negative store (e.g. grace timeout or empty transient response)
    cache.store(u"track1"_s, u"Title"_s, u"Artist"_s, 180.0, QString(), {});

    QVector<LyricSource> out;
    bool negative = false;
    QVERIFY(cache.load(u"track1"_s, &out, &negative));
    QVERIFY(!negative);
    QCOMPARE(out.size(), qsizetype(1));
    QCOMPARE(out.first().provider, LyricProvider::BLyricsRich);
    QCOMPARE(out.first().sync, LyricSync::Word);
}

void TestLyrics::cachePreservesWordSyncWhenStoringLineSync() {
    QTemporaryDir dir;
    LyricsDiskCache cache(dir.path());

    LyricSource wordSource;
    wordSource.provider = LyricProvider::BLyricsRich;
    wordSource.sync = LyricSync::Word;
    LyricLine l1;
    l1.time = 1.0;
    l1.text = u"Word-synced"_s;
    LyricSyllable syl;
    syl.start = 1.0;
    syl.end = 1.5;
    syl.text = u"Word"_s;
    l1.words.append(syl);
    wordSource.lines.append(l1);

    // Initial store with word-synced lyrics
    cache.store(u"track2"_s, u"Title"_s, u"Artist"_s, 180.0, QString(), { wordSource });

    // Subsequent store with line-synced lyrics (e.g. fast LRCLIB arriving first on a track switch)
    LyricSource lineSource;
    lineSource.provider = LyricProvider::LrclibSynced;
    lineSource.sync = LyricSync::Line;
    LyricLine l2;
    l2.time = 1.0;
    l2.text = u"Line-synced"_s;
    lineSource.lines.append(l2);

    cache.store(u"track2"_s, u"Title"_s, u"Artist"_s, 180.0, QString(), { lineSource });

    QVector<LyricSource> out;
    QVERIFY(cache.load(u"track2"_s, &out, nullptr));
    // Both sources should be present; word-sync was not lost
    QCOMPARE(out.size(), qsizetype(2));
    const auto hasWord = std::ranges::any_of(out, [](const LyricSource& s) {
        return s.provider == LyricProvider::BLyricsRich && s.sync == LyricSync::Word;
    });
    const auto hasLine = std::ranges::any_of(out, [](const LyricSource& s) {
        return s.provider == LyricProvider::LrclibSynced && s.sync == LyricSync::Line;
    });
    QVERIFY(hasWord);
    QVERIFY(hasLine);
}

// ------------------------------------------------------------------ translation helpers

void TestLyrics::scriptDetection() {
    QCOMPARE(scriptLanguage(u"こんにちは"_s), u"ja"_s);
    QCOMPARE(scriptLanguage(u"안녕"_s), u"ko"_s);
    QCOMPARE(scriptLanguage(u"你好"_s), u"zh"_s);
    QCOMPARE(scriptLanguage(u"Привет"_s), u"ru"_s);
    QVERIFY(scriptLanguage(u"hello"_s).isEmpty());
    QVERIFY(romanizesLanguage(u"ja"_s));
    QVERIFY(!romanizesLanguage(u"en"_s));
}

void TestLyrics::nonLatinSeesCjk() {
    QVERIFY(nonLatin(u"こんにちは"_s));
    QVERIFY(nonLatin(u"Привет"_s));
    QVERIFY(!nonLatin(u"café"_s));
    QVERIFY(!nonLatin(u"hello"_s));
}

void TestLyrics::romanizationLanguagePrefersTheScript() {
    QCOMPARE(romanizationLanguage(u"ja"_s, { u"こんにちは"_s }), u"ja"_s);
    QCOMPARE(romanizationLanguage(QString(), { u"こんにちは"_s, u"안녕"_s, u"さようなら"_s }), u"ja"_s);
    QCOMPARE(romanizationLanguage(QString(), { u"hello"_s }), u"auto"_s);
}

// ------------------------------------------------------------------ capability checker

namespace {

LyricsPrefs capabilityPrefs() {
    LyricsPrefs prefs;
    prefs.order = LyricsPrefs::mergeOrder(QString());
    return prefs;
}

CapabilityIdentity capabilityId(const QString& videoId = u"vid-1"_s, qreal duration = 200.0) {
    CapabilityIdentity id;
    id.artist = u"Artist"_s;
    id.title = u"Song"_s;
    id.album = u"Album"_s;
    id.videoId = videoId;
    id.duration = duration;
    return id;
}

void finishEndpoint(LyricCapabilityChecker& c, CapabilityEndpoint e, LyricSync sync) {
    const quint64 token = c.begin(e);
    c.complete(token, true, sync);
}

void finishEndpointNotFound(LyricCapabilityChecker& c, CapabilityEndpoint e) {
    const quint64 token = c.begin(e);
    c.completeNotFound(token);
}

void finishAllBetterEndpoints(LyricCapabilityChecker& c, const QVector<CapabilityEndpoint>& skip = {}) {
    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        const auto e = static_cast<CapabilityEndpoint>(i);
        if (skip.contains(e)) {
            continue;
        }
        if (LyricCapabilityChecker::maxSync(e) > LyricSync::Line
            || e == CapabilityEndpoint::LrclibSearch || e == CapabilityEndpoint::Youtube
            || e == CapabilityEndpoint::LocalFile) {
            finishEndpointNotFound(c, e);
        }
    }
}

} // namespace

void TestLyrics::capabilityInitialLineThenWordUpgrade() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity id = capabilityId();
    LyricCapabilityChecker c;
    c.reset(id);

    // Initial stream returns line-synced only; other better-sync providers still pending.
    finishEndpoint(c, CapabilityEndpoint::BetterLyricsStream, LyricSync::Line);
    const quint64 unison = c.begin(CapabilityEndpoint::Unison);
    const quint64 boidu = c.begin(CapabilityEndpoint::BoiduDirect);

    auto a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.pending);
    QVERIFY(!a.exhausted);
    QVERIFY(!a.betterFound);
    QVERIFY(a.pendingEndpoints.contains(CapabilityEndpoint::Unison));

    c.complete(unison, true, LyricSync::Word);
    c.completeNotFound(boidu);
    finishEndpointNotFound(c, CapabilityEndpoint::LyricsPlus);
    finishEndpointNotFound(c, CapabilityEndpoint::PortatoDirect);

    a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.betterFound);
    QVERIFY(!a.exhausted);
    QCOMPARE(a.bestFoundSync, LyricSync::Word);
    // The service applies the word source; the same evidence is then exhausted for line.
    a = c.assess(LyricSync::Word, prefs, id);
    QVERIFY(a.exhausted);
    QVERIFY(!a.betterFound);
}

void TestLyrics::capabilityInitialLineThenSyllableUpgrade() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity id = capabilityId();
    LyricCapabilityChecker c;
    c.reset(id);

    finishEndpoint(c, CapabilityEndpoint::LrclibSearch, LyricSync::Line);
    const quint64 stream = c.begin(CapabilityEndpoint::BetterLyricsStream);
    finishAllBetterEndpoints(c, { CapabilityEndpoint::BetterLyricsStream });

    auto a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.pending);
    QVERIFY(!a.exhausted);

    c.complete(stream, true, LyricSync::Syllable);
    a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.betterFound);
    QCOMPARE(a.bestFoundSync, LyricSync::Syllable);
    QVERIFY(!a.exhausted);
}

void TestLyrics::capabilityExhaustedWhenNoProviderBetter() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity id = capabilityId();
    LyricCapabilityChecker c;
    c.reset(id);
    finishEndpoint(c, CapabilityEndpoint::BetterLyricsStream, LyricSync::Line);
    finishAllBetterEndpoints(c, { CapabilityEndpoint::BetterLyricsStream });

    const auto a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.found);
    QVERIFY(a.exhausted);
    QVERIFY(!a.incomplete);
    QVERIFY(!a.pending);
    QVERIFY(!a.temporaryFailure);
    QVERIFY(!a.betterFound);
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, id).isEmpty());
}

void TestLyrics::capabilityTemporaryFailureRetriesBounded() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity id = capabilityId();
    LyricCapabilityChecker c;
    c.reset(id);
    finishEndpoint(c, CapabilityEndpoint::BetterLyricsStream, LyricSync::Line);
    finishAllBetterEndpoints(c, { CapabilityEndpoint::Unison });

    quint64 token = c.begin(CapabilityEndpoint::Unison);
    c.fail(token, true);
    auto a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.temporaryFailure);
    QVERIFY(a.incomplete);
    QVERIFY(!a.exhausted);
    QVERIFY(a.retryEndpoints.contains(CapabilityEndpoint::Unison));
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, id, false).isEmpty());
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, id, true).contains(CapabilityEndpoint::Unison));

    // Initial attempt + two retries; after the last failure it is terminal, not a loop.
    token = c.begin(CapabilityEndpoint::Unison);
    c.fail(token, true);
    token = c.begin(CapabilityEndpoint::Unison);
    c.fail(token, true);
    a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(!a.temporaryFailure);
    QVERIFY(a.permanentFailure);
    QVERIFY(a.exhausted);
    QVERIFY(a.failedEndpoints.contains(CapabilityEndpoint::Unison));
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, id, true).isEmpty());
}

void TestLyrics::capabilityNewTrackInvalidatesOldProbe() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity oldId = capabilityId(u"old-vid"_s);
    const CapabilityIdentity newId = capabilityId(u"new-vid"_s);
    LyricCapabilityChecker c;
    c.reset(oldId);
    const quint64 oldToken = c.begin(CapabilityEndpoint::Unison);
    finishEndpoint(c, CapabilityEndpoint::BetterLyricsStream, LyricSync::Line);

    c.reset(newId);
    // Late reply from the old track must not complete the new track's probe.
    c.complete(oldToken, true, LyricSync::Word);
    const auto a = c.assess(LyricSync::Line, prefs, newId);
    QVERIFY(!a.betterFound);
    QCOMPARE(a.bestFoundSync, LyricSync::Line);
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, newId).contains(CapabilityEndpoint::Unison));
}

void TestLyrics::capabilityCachedLineStillProbesRemote() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity id = capabilityId();
    LyricCapabilityChecker c;
    c.reset(id);

    // A cached line-synced source is active, but no provider evidence exists yet: the
    // cache must not be treated as an exhausted capability search.
    auto a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.incomplete);
    QVERIFY(!a.exhausted);
    const auto work = c.endpointsToProbe(LyricSync::Line, prefs, id);
    QVERIFY(work.contains(CapabilityEndpoint::BetterLyricsStream));
    QVERIFY(work.contains(CapabilityEndpoint::Unison));

    finishEndpoint(c, CapabilityEndpoint::Unison, LyricSync::Word);
    a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.betterFound);
    QCOMPARE(a.bestFoundSync, LyricSync::Word);
}

void TestLyrics::capabilityMultipleGranularities() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity id = capabilityId();
    LyricCapabilityChecker c;
    c.reset(id);
    finishEndpoint(c, CapabilityEndpoint::LrclibSearch, LyricSync::Line);
    finishEndpoint(c, CapabilityEndpoint::BetterLyricsStream, LyricSync::Line);
    finishEndpoint(c, CapabilityEndpoint::Unison, LyricSync::Word);
    finishEndpoint(c, CapabilityEndpoint::BoiduDirect, LyricSync::Syllable);
    finishEndpointNotFound(c, CapabilityEndpoint::LyricsPlus);
    finishEndpointNotFound(c, CapabilityEndpoint::PortatoDirect);

    auto a = c.assess(LyricSync::Line, prefs, id);
    QVERIFY(a.betterFound);
    QCOMPARE(a.bestFoundSync, LyricSync::Syllable);
    QCOMPARE(a.maxPotentialSync, LyricSync::Syllable);
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, id).isEmpty());

    a = c.assess(LyricSync::Word, prefs, id);
    QVERIFY(a.betterFound);
    QVERIFY(!a.exhausted);
    a = c.assess(LyricSync::Syllable, prefs, id);
    QVERIFY(a.exhausted);
    QVERIFY(!a.betterFound);
}

void TestLyrics::capabilityMetadataChangeMarksEvidenceStale() {
    const LyricsPrefs prefs = capabilityPrefs();
    const CapabilityIdentity settled = capabilityId(u"vid-1"_s, 200.0);
    const CapabilityIdentity early = capabilityId(QString(), 200.0);
    LyricCapabilityChecker c;
    c.reset(early);
    finishEndpoint(c, CapabilityEndpoint::Unison, LyricSync::Line);
    finishAllBetterEndpoints(c, { CapabilityEndpoint::Unison });
    QVERIFY(c.assess(LyricSync::Line, prefs, early).exhausted);

    // The resolved video id arriving later makes video-id-dependent evidence stale;
    // providers that never used the id stay terminal and are not re-queried.
    c.updateIdentity(settled);
    auto work = c.endpointsToProbe(LyricSync::Line, prefs, settled);
    QVERIFY(work.contains(CapabilityEndpoint::Unison));
    QVERIFY(work.contains(CapabilityEndpoint::BetterLyricsStream));
    // YouTube is plain-only, so it cannot improve an active line-synced source.
    QVERIFY(!work.contains(CapabilityEndpoint::Youtube));
    QVERIFY(!work.contains(CapabilityEndpoint::BoiduDirect));
    QVERIFY(!work.contains(CapabilityEndpoint::LyricsPlus));

    // An in-flight reply for old metadata must not complete the new evidence.
    c.reset(early);
    const quint64 oldToken = c.begin(CapabilityEndpoint::Unison);
    c.updateIdentity(settled);
    c.complete(oldToken, true, LyricSync::Word);
    const auto a = c.assess(LyricSync::Line, prefs, settled);
    QVERIFY(!a.betterFound);
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, settled).contains(CapabilityEndpoint::Unison));

    // An external token refresh makes Better Lyrics stream evidence stale too.
    CapabilityIdentity refreshed = settled;
    refreshed.tokenFingerprint = u"new-token-fingerprint"_s;
    c.reset(settled);
    finishEndpoint(c, CapabilityEndpoint::BetterLyricsStream, LyricSync::Line);
    finishAllBetterEndpoints(c, { CapabilityEndpoint::BetterLyricsStream });
    c.updateIdentity(refreshed);
    QVERIFY(c.endpointsToProbe(LyricSync::Line, prefs, refreshed)
                .contains(CapabilityEndpoint::BetterLyricsStream));
}

QTEST_GUILESS_MAIN(TestLyrics)
#include "tst_lyrics.moc"
