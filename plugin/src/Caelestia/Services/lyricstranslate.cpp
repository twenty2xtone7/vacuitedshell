#include "lyricstranslate.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qjsonarray.h>
#include <qnetworkaccessmanager.h>
#include <qnetworkreply.h>
#include <qnetworkrequest.h>
#include <qsavefile.h>
#include <qurlquery.h>

#include <algorithm>
#include <cmath>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

constexpr const char* kUnisonTranslate = "https://unison.betterlyrics.org/translate";
struct GoogleEndpoint {
    const char* url;
    const char* client;
};
constexpr GoogleEndpoint kGoogle[] = {
    { "https://translate.googleapis.com/translate_a/single", "gtx" },
    { "https://clients5.google.com/translate_a/single", "dict-chrome-ex" },
};
constexpr const char* kBatchSeparator = "\n\n;\n\n";

[[nodiscard]] QString trimOrEmpty(const QString& s) {
    return s.trimmed();
}

} // namespace

QString safeFileName(const QString& s) {
    QString out;
    out.reserve(s.size());
    for (const QChar c : s) {
        const ushort u = c.unicode();
        const bool ok = (u >= 'a' && u <= 'z') || (u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9')
            || u == '-' || u == '_';
        out.append(ok ? c : QChar(u'_'));
    }
    return out;
}

bool sameLang(const QString& a, const QString& b) {
    return a.split(u'-').first().split(u'_').first().toLower()
        == b.split(u'-').first().split(u'_').first().toLower();
}

QString scriptLanguage(const QString& s) {
    struct Range {
        uint32_t from;
        uint32_t to;
        const char* lang;
    };
    static const Range table[] = {
        { 0x3040, 0x309F, "ja" }, { 0x30A0, 0x30FF, "ja" }, { 0x31F0, 0x31FF, "ja" },
        { 0xFF66, 0xFF9F, "ja" }, { 0xAC00, 0xD7AF, "ko" }, { 0x1100, 0x11FF, "ko" },
        { 0x3130, 0x318F, "ko" }, { 0x4E00, 0x9FFF, "zh" }, { 0x3400, 0x4DBF, "zh" },
        { 0xF900, 0xFAFF, "zh" }, { 0x20000, 0x2A6DF, "zh" }, { 0x0400, 0x04FF, "ru" },
        { 0x0500, 0x052F, "ru" }, { 0x0900, 0x097F, "hi" }, { 0x0600, 0x06FF, "ar" },
        { 0x0750, 0x077F, "ar" }, { 0x0E00, 0x0E7F, "th" }, { 0x0370, 0x03FF, "el" },
        { 0x0590, 0x05FF, "he" }, { 0x0980, 0x09FF, "bn" }, { 0x0B80, 0x0BFF, "ta" },
        { 0x0C00, 0x0C7F, "te" }, { 0x0D00, 0x0D7F, "ml" }, { 0x0C80, 0x0CFF, "kn" },
        { 0x0A80, 0x0AFF, "gu" }, { 0x0A00, 0x0A7F, "pa" }, { 0x0D80, 0x0DFF, "si" },
        { 0x1000, 0x109F, "my" }, { 0x10A0, 0x10FF, "ka" }, { 0x1780, 0x17FF, "km" },
        { 0x0E80, 0x0EFF, "lo" }
    };
    for (const auto& r : table) {
        for (const QChar c : s) {
            const uint32_t u = c.unicode();
            if (u >= r.from && u <= r.to) {
                return QString::fromLatin1(r.lang);
            }
        }
    }
    return {};
}

bool nonLatin(const QString& s) {
    for (const QChar c : s) {
        if (!c.isLetter()) {
            continue;
        }
        const uint32_t u = c.unicode();
        const bool latin = u <= 0x024F || (u >= 0x1E00 && u <= 0x1EFF)
            || (u >= 0x2C60 && u <= 0x2C7F) || (u >= 0xA720 && u <= 0xA7FF)
            || (u >= 0xFF21 && u <= 0xFF5A);
        if (!latin) {
            return true;
        }
    }
    return false;
}

bool romanizesLanguage(const QString& lang) {
    static const char* kLangs[] = { "ja", "ko", "zh", "ru", "hi", "ar", "th", "el", "he", "bn",
        "ta", "te", "ml", "kn", "gu", "pa", "si", "my", "ka", "km", "lo", "uk", "bg", "sr",
        "fa", "ur" };
    for (const char* l : kLangs) {
        if (sameLang(lang, QString::fromLatin1(l))) {
            return true;
        }
    }
    return false;
}

QString romanizationLanguage(const QString& lang, const QStringList& lines) {
    if (!lang.isEmpty() && romanizesLanguage(lang)) {
        return lang;
    }
    QVector<QPair<QString, int>> tally;
    for (const QString& l : lines) {
        const QString d = scriptLanguage(l);
        if (d.isEmpty()) {
            continue;
        }
        bool found = false;
        for (auto& [key, count] : tally) {
            if (key == d) {
                ++count;
                found = true;
                break;
            }
        }
        if (!found) {
            tally.append({ d, 1 });
        }
    }
    if (tally.isEmpty()) {
        return u"auto"_s;
    }
    const auto best = std::ranges::max_element(tally, {}, [](const auto& p) { return p.second; });
    return best->first;
}

LyricsTranslation::LyricsTranslation(QObject* parent)
    : QObject(parent)
    , m_nam(new QNetworkAccessManager(this)) { }

void LyricsTranslation::setCacheDir(const QString& dir) {
    m_dir = dir;
}

void LyricsTranslation::cancel() {
    m_id = -1;
}

void LyricsTranslation::post(const QUrl& url, const QByteArray& body, const QByteArray& contentType,
    const std::function<void(QNetworkReply*)>& done) {
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::ContentTypeHeader, contentType);
    req.setRawHeader("User-Agent"_ba, "caelestia-shell/lyrics"_ba);
    req.setTransferTimeout(15000);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    auto* reply = m_nam->post(req, body);
    connect(reply, &QNetworkReply::finished, this, [reply, done] {
        reply->deleteLater();
        done(reply);
    });
}

void LyricsTranslation::request(qint64 id, const QString& cacheKey, const QStringList& lines,
    const QString& lang, const QString& target) {
    m_id = id;
    m_cacheKey = cacheKey;
    m_lines = lines;
    m_lang = lang;
    m_target = target;
    m_complete = true;
    m_roman.clear();
    m_trans.clear();
    m_uniq.clear();
    m_needRoman.clear();
    m_needTrans.clear();
    m_needRomanIdx.clear();
    m_needTransIdx.clear();
    m_romanSep = u"0000"_s;

    const QString file = m_dir + u'/' + safeFileName(u"%1_%2"_s.arg(cacheKey, target)) + u".json"_s;
    QFile f(file);
    if (f.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        f.close();
        if (doc.isObject()) {
            const QJsonObject o = doc.object();
            const QJsonArray roman = o.value(u"roman"_s).toArray();
            const QJsonArray trans = o.value(u"trans"_s).toArray();
            if (roman.size() == lines.size() && trans.size() == lines.size()) {
                QStringList r;
                QStringList t;
                for (const auto& v : roman) {
                    r.append(v.toString());
                }
                for (const auto& v : trans) {
                    t.append(v.toString());
                }
                emit ready(id, r, t, true, true);
                m_id = -1;
                return;
            }
        }
    }

    // Distinct non-empty lines only; choruses repeat.
    for (const QString& raw : lines) {
        const QString line = raw.trimmed();
        if (line.isEmpty() || line == u"♪"_s) {
            continue;
        }
        if (!m_uniq.contains(line)) {
            m_uniq.append(line);
        }
    }
    if (m_uniq.isEmpty()) {
        m_id = -1;
        emit ready(id, QStringList(lines.size(), QString()), QStringList(lines.size(), QString()),
            false, false);
        return;
    }

    for (const QString& u : std::as_const(m_uniq)) {
        if (nonLatin(u)) {
            m_needRomanIdx.append(m_uniq.indexOf(u));
        }
        m_needTransIdx.append(m_uniq.indexOf(u));
    }
    for (const int i : std::as_const(m_needRomanIdx)) {
        m_needRoman.append(m_uniq.at(i));
    }
    for (const int i : std::as_const(m_needTransIdx)) {
        m_needTrans.append(m_uniq.at(i));
    }

    startUnison();
}

void LyricsTranslation::startUnison() {
    const qint64 id = m_id;
    QJsonObject body;
    QJsonArray arr;
    for (const QString& l : std::as_const(m_uniq)) {
        arr.append(l);
    }
    body.insert(u"lines"_s, arr);
    body.insert(u"to"_s, m_target);
    if (!m_lang.isEmpty()) {
        body.insert(u"from"_s, m_lang);
    }

    post(QUrl(QString::fromLatin1(kUnisonTranslate)), QJsonDocument(body).toJson(QJsonDocument::Compact),
        "application/json"_ba, [this, id](QNetworkReply* reply) {
            if (!alive(id)) {
                return;
            }
            QVector<QString> trans(m_uniq.size());
            QVector<QString> roman(m_uniq.size());
            const bool ok = reply->error() == QNetworkReply::NoError;
            if (ok) {
                const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
                const QJsonArray rows = doc.object().value(u"lines"_s).toArray();
                if (rows.size() != m_uniq.size()) {
                    m_complete = false;
                } else {
                    for (qsizetype i = 0; i < rows.size(); ++i) {
                        const QJsonObject r = rows.at(i).toObject();
                        const bool needs = r.value(u"needsTranslation"_s).toBool(true);
                        const QString t = r.value(u"translation"_s).toString().trimmed();
                        if (needs && !t.isEmpty() && !t.compare(m_uniq.at(i), Qt::CaseInsensitive)) {
                            trans[i] = t;
                        }
                        const QString ro = r.value(u"romanization"_s).toString().trimmed();
                        if (!ro.isEmpty() && !ro.compare(m_uniq.at(i), Qt::CaseInsensitive)) {
                            roman[i] = ro;
                        }
                    }
                }
            }
            m_roman.clear();
            m_trans.clear();
            for (qsizetype i = 0; i < m_uniq.size(); ++i) {
                m_roman.append(nonLatin(m_uniq.at(i)) ? roman.value(i) : QString());
                m_trans.append(trans.value(i));
            }
            startGoogleRoman();
        });
}

void LyricsTranslation::startGoogleRoman() {
    const qint64 id = m_id;

    QStringList texts;
    QVector<int> idx;
    for (qsizetype i = 0; i < m_uniq.size(); ++i) {
        if (m_roman.value(i).isEmpty() && nonLatin(m_uniq.at(i))) {
            texts.append(m_uniq.at(i));
            idx.append(static_cast<int>(i));
        }
    }
    if (texts.isEmpty()) {
        startGoogleTranslate();
        return;
    }

    QString sep = u"0000"_s;
    while (std::ranges::any_of(texts, [&sep](const QString& l) { return l.contains(sep); })) {
        sep += u'0';
    }
    m_romanSep = sep;
    const QString lang = romanizationLanguage(m_lang, texts);
    const QString joined = texts.join(u' ' + sep + u' ');

    QUrl url(QString::fromLatin1(kGoogle[0].url));
    QUrlQuery q;
    q.addQueryItem(u"client"_s, QString::fromLatin1(kGoogle[0].client));
    q.addQueryItem(u"sl"_s, lang);
    q.addQueryItem(u"tl"_s, lang + u"-Latn"_s);
    q.addQueryItem(u"dt"_s, u"t"_s);
    q.addQueryItem(u"dt"_s, u"rm"_s);
    url.setQuery(q);

    QUrlQuery form;
    form.addQueryItem(u"q"_s, joined);

    post(url, form.toString(QUrl::FullyEncoded).toUtf8(), "application/x-www-form-urlencoded"_ba,
        [this, id, idx, sep, lang, joined](QNetworkReply* r1) {
            if (!alive(id)) {
                return;
            }
            const auto apply = [this, idx, sep, joined](QJsonArray parts) {
                QString full;
                for (const auto& p : parts) {
                    const QJsonArray row = p.toArray();
                    const QString s = row.size() > 3 ? row.at(3).toString() : row.at(2).toString();
                    full += s;
                }
                const QStringList out = full.split(sep);
                if (out.size() != idx.size()) {
                    return false;
                }
                for (qsizetype k = 0; k < idx.size(); ++k) {
                    m_roman[idx.at(k)] = out.at(k).trimmed();
                }
                return true;
            };

            if (r1->error() == QNetworkReply::NoError) {
                const QJsonDocument doc = QJsonDocument::fromJson(r1->readAll());
                if (apply(doc.array().at(0).toArray())) {
                    startGoogleTranslate();
                    return;
                }
            }
            // The Chrome dictionary extension's client, for when gtx rate-limits.
            QUrl url2(QString::fromLatin1(kGoogle[1].url));
            QUrlQuery q2;
            q2.addQueryItem(u"client"_s, QString::fromLatin1(kGoogle[1].client));
            q2.addQueryItem(u"sl"_s, lang);
            q2.addQueryItem(u"tl"_s, lang + u"-Latn"_s);
            q2.addQueryItem(u"dt"_s, u"t"_s);
            q2.addQueryItem(u"dt"_s, u"rm"_s);
            url2.setQuery(q2);
            QUrlQuery f2;
            f2.addQueryItem(u"q"_s, joined);
            post(url2, f2.toString(QUrl::FullyEncoded).toUtf8(),
                "application/x-www-form-urlencoded"_ba, [this, id, apply](QNetworkReply* r2) {
                    if (!alive(id)) {
                        return;
                    }
                    if (r2->error() == QNetworkReply::NoError) {
                        apply(QJsonDocument::fromJson(r2->readAll()).array().at(0).toArray());
                    }
                    startGoogleTranslate();
                });
        });
}

void LyricsTranslation::startGoogleTranslate() {
    const qint64 id = m_id;

    // A translation is only worth fetching when the target differs from the lyrics'
    // language, or when some line isn't in the target's script at all.
    bool worth = sameLang(m_lang, m_target) == false;
    if (!worth) {
        for (qsizetype i = 0; i < m_uniq.size(); ++i) {
            if (m_trans.value(i).isEmpty() && nonLatin(m_uniq.at(i))) {
                worth = true;
                break;
            }
        }
    }

    QStringList texts;
    QVector<int> idx;
    if (worth) {
        for (qsizetype i = 0; i < m_uniq.size(); ++i) {
            if (m_trans.value(i).isEmpty()) {
                texts.append(m_uniq.at(i));
                idx.append(static_cast<int>(i));
            }
        }
    }
    if (texts.isEmpty()) {
        finish();
        return;
    }

    // Non-Latin lines first, like the extension, so one language leads detection.
    QStringList ordered;
    QVector<int> orderedIdx;
    for (qsizetype k = 0; k < texts.size(); ++k) {
        if (nonLatin(texts.at(k))) {
            ordered.append(texts.at(k));
            orderedIdx.append(idx.at(k));
        }
    }
    for (qsizetype k = 0; k < texts.size(); ++k) {
        if (!nonLatin(texts.at(k))) {
            ordered.append(texts.at(k));
            orderedIdx.append(idx.at(k));
        }
    }

    const QString joined = ordered.join(QString::fromLatin1(kBatchSeparator));

    QUrl url(QString::fromLatin1(kGoogle[0].url));
    QUrlQuery q;
    q.addQueryItem(u"client"_s, QString::fromLatin1(kGoogle[0].client));
    q.addQueryItem(u"sl"_s, u"auto"_s);
    q.addQueryItem(u"tl"_s, m_target);
    q.addQueryItem(u"dt"_s, u"t"_s);
    url.setQuery(q);
    QUrlQuery form;
    form.addQueryItem(u"q"_s, joined);

    post(url, form.toString(QUrl::FullyEncoded).toUtf8(), "application/x-www-form-urlencoded"_ba,
        [this, id, orderedIdx, joined, count = ordered.size()](QNetworkReply* r1) {
            if (!alive(id)) {
                return;
            }
            const auto apply = [this, orderedIdx, joined, count](QJsonArray parts) {
                QString text;
                for (const auto& p : parts) {
                    text += p.toArray().at(0).toString();
                }
                bool ok = false;
                const QStringList out = splitTranslation(text, count, &ok);
                if (!ok) {
                    return false;
                }
                for (qsizetype k = 0; k < orderedIdx.size(); ++k) {
                    const QString t = out.at(k).trimmed();
                    if (!t.isEmpty() && t.compare(m_uniq.at(orderedIdx.at(k)), Qt::CaseInsensitive)) {
                        m_trans[orderedIdx.at(k)] = t;
                    }
                }
                return true;
            };

            if (r1->error() == QNetworkReply::NoError) {
                if (apply(QJsonDocument::fromJson(r1->readAll()).array().at(0).toArray())) {
                    finish();
                    return;
                }
            }
            QUrl url2(QString::fromLatin1(kGoogle[1].url));
            QUrlQuery q2;
            q2.addQueryItem(u"client"_s, QString::fromLatin1(kGoogle[1].client));
            q2.addQueryItem(u"sl"_s, u"auto"_s);
            q2.addQueryItem(u"tl"_s, m_target);
            q2.addQueryItem(u"dt"_s, u"t"_s);
            url2.setQuery(q2);
            QUrlQuery f2;
            f2.addQueryItem(u"q"_s, joined);
            post(url2, f2.toString(QUrl::FullyEncoded).toUtf8(),
                "application/x-www-form-urlencoded"_ba, [this, id, apply](QNetworkReply* r2) {
                    if (!alive(id)) {
                        return;
                    }
                    if (r2->error() == QNetworkReply::NoError) {
                        apply(QJsonDocument::fromJson(r2->readAll()).array().at(0).toArray());
                    } else {
                        m_complete = false;
                    }
                    finish();
                });
        });
}

QStringList LyricsTranslation::splitTranslation(
    const QString& text, qsizetype count, bool* ok) const {
    QStringList out = text.split(QString::fromLatin1(kBatchSeparator));
    if (out.size() < count) {
        const QStringList semi = text.split(u';', Qt::SkipEmptyParts);
        const QStringList nl = text.split(u'\n', Qt::SkipEmptyParts);
        if (semi.size() == count) {
            out = semi;
        } else if (nl.size() == count) {
            out = nl;
        } else if (out.size() == 1 && count > 1) {
            if (ok) {
                *ok = false;
            }
            return {};
        }
    }
    if (ok) {
        *ok = true;
    }
    return out;
}

void LyricsTranslation::finish() {
    const qint64 id = m_id;
    if (id < 0) {
        return;
    }

    const auto pick = [this](const QStringList& table, const QString& line) {
        const QString l = line.trimmed();
        if (l.isEmpty()) {
            return QString();
        }
        const qsizetype at = m_uniq.indexOf(l);
        return at < 0 ? QString() : table.value(at);
    };

    QStringList roman;
    QStringList trans;
    roman.reserve(m_lines.size());
    trans.reserve(m_lines.size());
    for (const QString& l : std::as_const(m_lines)) {
        roman.append(pick(m_roman, l));
        trans.append(pick(m_trans, l));
    }

    if (m_complete && !m_dir.isEmpty()) {
        QDir().mkpath(m_dir);
        QSaveFile f(m_dir + u'/' + safeFileName(u"%1_%2"_s.arg(m_cacheKey, m_target)) + u".json"_s);
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            QJsonArray r;
            QJsonArray t;
            for (const QString& v : std::as_const(roman)) {
                r.append(v.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(v));
            }
            for (const QString& v : std::as_const(trans)) {
                t.append(v.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(v));
            }
            QJsonObject o;
            o.insert(u"roman"_s, r);
            o.insert(u"trans"_s, t);
            const QByteArray bytes = QJsonDocument(o).toJson(QJsonDocument::Compact);
            if (f.write(bytes) == bytes.size()) {
                f.commit();
            }
        }
    }

    m_id = -1;
    emit ready(id, roman, trans, m_complete, false);
}

} // namespace caelestia::shell::services
