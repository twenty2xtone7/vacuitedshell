#include "lyricsprefs.hpp"

#include <qjsonarray.h>

#include <algorithm>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

[[nodiscard]] QString pinKey(const QString& videoId, LyricProvider p) {
    return videoId + u'|' + providerKey(p);
}

[[nodiscard]] QString baseLang(const QString& lang) {
    const qsizetype at = lang.indexOf(u'-');
    const qsizetype underscore = lang.indexOf(u'_');
    qsizetype cut = -1;
    if (at >= 0 && underscore >= 0) {
        cut = std::min(at, underscore);
    } else {
        cut = std::max(at, underscore);
    }
    return (cut > 0 ? lang.left(cut) : lang).toLower();
}

} // namespace

bool LyricsPrefs::enabled(LyricProvider p) const {
    for (const auto& [q, on] : order) {
        if (q == p) {
            return on;
        }
    }
    return false;
}

void LyricsPrefs::setEnabled(LyricProvider p, bool on) {
    for (auto& [q, flag] : order) {
        if (q == p) {
            flag = on;
            return;
        }
    }
    order.append({ p, on });
}

void LyricsPrefs::moveTo(LyricProvider p, qsizetype index) {
    qsizetype from = -1;
    bool on = true;
    for (qsizetype i = 0; i < order.size(); ++i) {
        if (order.at(i).first == p) {
            from = i;
            on = order.at(i).second;
            break;
        }
    }
    if (from < 0) {
        return;
    }
    if (index == from) {
        return;
    }
    order.removeAt(from);
    if (index > from) {
        --index;
    }
    order.insert(std::clamp<qsizetype>(index, 0, order.size()), { p, on });
}

QString LyricsPrefs::orderString() const {
    QStringList parts;
    parts.reserve(order.size());
    for (const auto& [p, on] : order) {
        parts.append(on ? providerKey(p) : u"d_"_s + providerKey(p));
    }
    return parts.join(u',');
}

QVector<QPair<LyricProvider, bool>> LyricsPrefs::mergeOrder(const QString& stored) {
    const QVector<LyricProvider> all = allProviders();

    QVector<QPair<LyricProvider, bool>> order;
    for (const QString& raw : stored.split(u',', Qt::SkipEmptyParts)) {
        QString k = raw.trimmed();
        bool on = true;
        if (k.startsWith(u"d_"_s)) {
            on = false;
            k = k.mid(2);
        }
        LyricProvider p = LyricProvider::BLyricsRich;
        if (providerFromKey(k, &p) && !std::ranges::any_of(order, [p](const auto& o) { return o.first == p; })) {
            order.append({ p, on });
        }
    }

    const auto position = [&order](LyricProvider p) {
        for (qsizetype i = 0; i < order.size(); ++i) {
            if (order.at(i).first == p) {
                return i;
            }
        }
        return qsizetype(-1);
    };

    for (qsizetype di = 0; di < all.size(); ++di) {
        const LyricProvider p = all.at(di);
        if (position(p) >= 0) {
            continue;
        }
        qsizetype at = -1;
        if (p == LyricProvider::OriginalRetimed) {
            // It retimes another source's sheet, so it sits with the untimed ones.
            at = order.size();
            for (qsizetype i = 0; i < order.size(); ++i) {
                if (providerDefaultSync(order.at(i).first) == LyricSync::Unsynced) {
                    at = i;
                    break;
                }
            }
        } else {
            for (qsizetype j = di; j-- > 0;) {
                const qsizetype pos = position(all.at(j));
                if (pos >= 0) {
                    at = pos + 1;
                    break;
                }
            }
            if (at < 0) {
                for (qsizetype j = di + 1; j < all.size(); ++j) {
                    const qsizetype pos = position(all.at(j));
                    if (pos >= 0) {
                        at = pos;
                        break;
                    }
                }
            }
            if (at < 0) {
                at = order.size();
            }
        }
        order.insert(at, { p, !providerIsNetease(p) });
    }
    return order;
}

QVector<LyricProvider> LyricsPrefs::available(const QVector<LyricSource>& sources) const {
    QVector<LyricProvider> out;
    for (const auto& [p, on] : order) {
        if (!on) {
            continue;
        }
        for (const auto& s : sources) {
            if (s.provider == p && usable(s)) {
                out.append(p);
                break;
            }
        }
    }
    for (const auto& s : sources) {
        if (s.provider != LyricProvider::MusixmatchSaved || !usable(s)) {
            continue;
        }
        if (!out.contains(s.provider)) {
            out.append(s.provider);
        }
    }
    return out;
}

LyricProvider LyricsPrefs::choose(const QString& videoId, const QVector<LyricSource>& sources) const {
    const QVector<LyricProvider> avail = available(sources);
    if (avail.isEmpty()) {
        return LyricProvider::LocalFile;
    }
    for (const auto& [key, pin] : pins.asKeyValueRange()) {
        if (key != videoId) {
            continue;
        }
        if (avail.contains(pin)) {
            return pin;
        }
    }
    return avail.first();
}

bool LyricsPrefs::hasPin(const QString& videoId) const {
    return pins.contains(videoId);
}

qreal LyricsPrefs::songOffset(const QString& videoId, LyricProvider p) const {
    const auto exact = songOffsets.constFind(pinKey(videoId, p));
    if (exact != songOffsets.constEnd()) {
        return exact.value();
    }
    const auto legacy = legacyOffsets.constFind(videoId);
    return legacy == legacyOffsets.constEnd() ? 0.0 : legacy.value();
}

void LyricsPrefs::setSongOffset(const QString& videoId, LyricProvider p, qreal value) {
    if (qFuzzyIsNull(value)) {
        songOffsets.remove(pinKey(videoId, p));
        return;
    }
    songOffsets.insert(pinKey(videoId, p), value);
}

qreal LyricsPrefs::offset(const QString& videoId, LyricProvider p, bool richsync) const {
    return globalOffset + songOffset(videoId, p) + (richsync ? wordTrim : lineTrim);
}

QJsonObject LyricsPrefs::toJson() const {
    QJsonObject o;
    o.insert(u"version"_s, 1);
    o.insert(u"providers"_s, orderString());
    o.insert(u"lang"_s, target);
    o.insert(u"offset"_s, globalOffset);
    o.insert(u"trimWord"_s, wordTrim);
    o.insert(u"trimLine"_s, lineTrim);

    QJsonObject offs;
    for (const auto& [k, v] : songOffsets.asKeyValueRange()) {
        offs.insert(k, v);
    }
    o.insert(u"songOffsets"_s, offs);

    QJsonObject pinObj;
    for (const auto& [k, v] : pins.asKeyValueRange()) {
        pinObj.insert(k, providerKey(v));
    }
    o.insert(u"pins"_s, pinObj);

    QJsonObject legacy;
    for (const auto& [k, v] : legacyOffsets.asKeyValueRange()) {
        legacy.insert(k, v);
    }
    o.insert(u"legacyOffsets"_s, legacy);

    QJsonObject legacyPin;
    for (const auto& [k, v] : legacyPins.asKeyValueRange()) {
        legacyPin.insert(k, providerKey(v));
    }
    o.insert(u"legacyPins"_s, legacyPin);
    return o;
}

LyricsPrefs LyricsPrefs::fromJson(const QJsonObject& o) {
    LyricsPrefs p;
    p.order = mergeOrder(o.value(u"providers"_s).toString());
    const QString lang = o.value(u"lang"_s).toString();
    p.target = lang.isEmpty() ? u"en"_s : lang;
    p.globalOffset = o.value(u"offset"_s).toDouble();
    p.wordTrim = o.value(u"trimWord"_s).toDouble();
    p.lineTrim = o.value(u"trimLine"_s).toDouble();

    const QJsonObject offs = o.value(u"songOffsets"_s).toObject();
    for (auto it = offs.begin(); it != offs.end(); ++it) {
        p.songOffsets.insert(it.key(), it.value().toDouble());
    }
    const QJsonObject pinObj = o.value(u"pins"_s).toObject();
    for (auto it = pinObj.begin(); it != pinObj.end(); ++it) {
        LyricProvider prov = LyricProvider::BLyricsRich;
        if (providerFromKey(it.value().toString(), &prov)) {
            p.pins.insert(it.key(), prov);
        }
    }
    const QJsonObject legacy = o.value(u"legacyOffsets"_s).toObject();
    for (auto it = legacy.begin(); it != legacy.end(); ++it) {
        p.legacyOffsets.insert(it.key(), it.value().toDouble());
    }
    const QJsonObject legacyPin = o.value(u"legacyPins"_s).toObject();
    for (auto it = legacyPin.begin(); it != legacyPin.end(); ++it) {
        LyricProvider prov = LyricProvider::BLyricsRich;
        if (providerFromKey(it.value().toString(), &prov)) {
            p.legacyPins.insert(it.key(), prov);
        }
    }
    return p;
}

QString shippedTranslation(const LyricLine& l, const QString& target) {
    if (l.translations.isEmpty()) {
        return {};
    }
    const auto exact = l.translations.constFind(target);
    if (exact != l.translations.constEnd()) {
        return exact.value();
    }
    const QString base = baseLang(target);
    for (auto it = l.translations.begin(); it != l.translations.end(); ++it) {
        if (baseLang(it.key()) == base) {
            return it.value();
        }
    }
    return {};
}

} // namespace caelestia::shell::services
