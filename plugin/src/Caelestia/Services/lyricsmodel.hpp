#pragma once

// Shared lyric data model, mirroring ytm-rs `src/lyrics.rs` (`LyricLine`, `LyricPart`,
// `Lyrics`, `Provider`, `Sync`). Frame times are kept in seconds for the QML renderer;
// the parsers convert the providers' milliseconds exactly like the upstream parsers do.

#include <qmap.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qvector.h>

namespace caelestia::shell::services {

/// How finely a set of lines is timed. Ordered: a later value is finer.
enum class LyricSync {
    Unsynced = 0,
    Line = 1,
    Word = 2,
    Syllable = 3,
};

/// The source of one set of lyrics. Every ytm-rs `Provider` is here; `LocalFile` and
/// `LyricsPlusSynced` are the shell's own sources, kept in the same ranking.
enum class LyricProvider {
    LocalFile,
    BLyricsRich,
    UnisonRich,
    BinimumRich,
    UnisonWord,
    PortatoRich,
    NeteaseWord,
    LyricsPlusSynced,
    BLyricsSynced,
    UnisonSynced,
    BinimumSynced,
    LrclibSynced,
    LegatoSynced,
    NeteaseSynced,
    OriginalRetimed,
    UnisonPlain,
    LrclibPlain,
    NeteasePlain,
    YoutubePlain,
    MusixmatchSaved,
};

/// A timed piece of a line: a syllable, a word or several words.
/// `bg` marks background vocals, shown on their own row under the line.
struct LyricSyllable {
    qreal start = 0.0;
    qreal end = 0.0;
    QString text;
    bool trailingSpace = false;
    bool bg = false;
};

struct LyricLine {
    qreal time = 0.0;
    qreal endTime = 0.0;
    QString text;
    QVector<LyricSyllable> words;
    QVector<LyricSyllable> bgWords;
    QString bgText;
    /// Translations shipped with the lyrics, by language tag.
    QMap<QString, QString> translations;
    /// The translation picked for the listener's target language (resolved on apply).
    QString translation;
    /// Romanization shipped with the lyrics, and its timing when it has some.
    QString romanization;
    QVector<LyricSyllable> timedRoman;
    QString agent;
    bool oppositeTurn = false;
    /// A gap of more than five seconds nobody sings over (`insertInstrumentals`).
    bool instrumental = false;

    [[nodiscard]] qreal end() const { return time + (endTime - time); }
};

struct UnisonCredit {
    QString videoId;
    QString submitterName;
    QString submitterKey;
};

/// One source's complete lyrics for a song.
struct LyricSource {
    LyricProvider provider = LyricProvider::LocalFile;
    QVector<LyricLine> lines;
    LyricSync sync = LyricSync::Unsynced;
    QString language;
    QStringList songwriters;
    UnisonCredit credit;
    bool hasCredit = false;
};

/// `Provider::ALL`, in ytm-rs default priority order, with the shell's local files first.
[[nodiscard]] QVector<LyricProvider> allProviders();

/// The extension's key for a provider (also how the order is stored).
[[nodiscard]] QString providerKey(LyricProvider p);

/// Parse a stored key. Also reads the shell's legacy names ("Boidu", "NetEase", ...).
[[nodiscard]] bool providerFromKey(const QString& key, LyricProvider* out);

[[nodiscard]] QString providerLabel(LyricProvider p);
[[nodiscard]] LyricSync providerDefaultSync(LyricProvider p);

[[nodiscard]] bool providerIsUnison(LyricProvider p);
/// NetEase is only asked while one of these is on; they start off.
[[nodiscard]] bool providerIsNetease(LyricProvider p);
[[nodiscard]] bool providerIsPlain(LyricProvider p);

/// `derive_sync`: word-synced if any sung line has a part with a duration; plain if
/// every line starts at zero; else line.
[[nodiscard]] LyricSync deriveSync(const QVector<LyricLine>& lines);

/// Add or update a provider's source in a track's pool. A later answer for the same
/// provider never downgrades a finer sync class (e.g. cached word timing replaced by
/// a line-only response).
void upsertSource(QVector<LyricSource>& sources, LyricSource source);

/// Lyrics worth showing: some line is sung (the extension's `hideInstrumentalOnly`).
[[nodiscard]] bool usable(const LyricSource& s);
[[nodiscard]] bool usableLines(const QVector<LyricLine>& lines);

/// `insert_instrumentals`: `LyricLine`s for gaps over five seconds before, between and
/// after the sung lines. Marks them `instrumental` and leaves their text empty.
[[nodiscard]] QVector<LyricLine> insertInstrumentals(QVector<LyricLine> lines, qreal songSecs);

/// Lyrics as LRC, a `[mm:ss.xx]` line each (`to_lrc`). `shiftSecs` is added to every
/// stamp: the song's own timing.
[[nodiscard]] QString toLrc(const LyricSource& s, qreal shiftSecs);
/// The words, a sung line each.
[[nodiscard]] QString plainWords(const LyricSource& s);
/// The lyrics to copy: a line each as shown, without times or breaks nobody sings over.
[[nodiscard]] QString copyText(const LyricSource& s);
/// A line's words as shown: its timed words joined, then the background vocals.
[[nodiscard]] QString lineWords(const LyricLine& l);

} // namespace caelestia::shell::services
