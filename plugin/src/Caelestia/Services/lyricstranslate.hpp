#pragma once

// Romanization and translation of lyric lines the way the better-lyrics extension gets
// them (its `translation.ts`), ported from ytm-rs `src/translate.rs`: Unison's translate
// endpoint first, which answers both at once, then Google's keyless `gtx` endpoint
// (falling back to the Chrome dictionary extension's client) for whatever is still
// missing. Results are cached on disk per song, source and target language.

#include <qobject.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qurl.h>
#include <qvector.h>

#include <functional>

class QNetworkAccessManager;
class QNetworkReply;

namespace caelestia::shell::services {

/// The language a script points to, in the extension's detection order.
[[nodiscard]] QString scriptLanguage(const QString& s);
/// Whether a line has letters outside the Latin script.
[[nodiscard]] bool nonLatin(const QString& s);
/// Whether two language tags name the same language ("pt-BR" and "pt").
[[nodiscard]] bool sameLang(const QString& a, const QString& b);
/// Whether Google can romanize `lang`.
[[nodiscard]] bool romanizesLanguage(const QString& lang);
/// `resolveRomanizationLanguage`: the lyrics' language when Google romanizes it, else
/// the script most lines are written in, else "auto".
[[nodiscard]] QString romanizationLanguage(const QString& lang, const QStringList& lines);
/// A name safe for a file on disk.
[[nodiscard]] QString safeFileName(const QString& s);

class LyricsTranslation : public QObject {
    Q_OBJECT

public:
    explicit LyricsTranslation(QObject* parent = nullptr);

    void setCacheDir(const QString& dir);

    /// Romanization (non-Latin lines only) and translation into `target` for `lines`.
    /// `cacheKey` names the song and source; `lang` is the language the lyrics say
    /// they're in. Answers from the disk cache when it holds an answer for the same lines.
    void request(qint64 id, const QString& cacheKey, const QStringList& lines,
        const QString& lang, const QString& target);
    void cancel();

    [[nodiscard]] bool busy() const { return m_id >= 0; }

signals:
    /// Index-aligned with the lines asked for; empty where nothing was found.
    void ready(qint64 id, const QStringList& roman, const QStringList& trans, bool complete,
        bool fromCache);

private:
    void startUnison();
    void startGoogleRoman();
    void startGoogleTranslate();
    void finish();
    void post(const QUrl& url, const QByteArray& body, const QByteArray& contentType,
        const std::function<void(QNetworkReply*)>& done);
    [[nodiscard]] bool alive(qint64 id) const { return m_id >= 0 && m_id == id; }
    [[nodiscard]] QStringList splitTranslation(const QString& text, qsizetype count,
        bool* ok) const;

    QNetworkAccessManager* m_nam = nullptr;
    QString m_dir;

    qint64 m_id = -1;
    QString m_cacheKey;
    QString m_target;
    QString m_lang;
    QStringList m_lines;
    QStringList m_uniq;
    QStringList m_roman;
    QStringList m_trans;
    QStringList m_needRoman;
    QStringList m_needTrans;
    QVector<int> m_needRomanIdx;
    QVector<int> m_needTransIdx;
    bool m_complete = true;
    QString m_romanSep;
};

} // namespace caelestia::shell::services
