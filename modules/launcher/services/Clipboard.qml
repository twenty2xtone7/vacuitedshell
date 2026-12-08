pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.services
import qs.utils

Singleton {
    id: root

    // Public reactive state
    property int revision: 0
    property bool loaded: false
    property bool available: true
    property int totalCount: 0
    property int pinnedCount: 0
    property int imageCount: 0
    property int textCount: 0

    // Paths (zero hardcoded user paths; private runtime tmpfs with cache fallback)
    readonly property string runtimeCacheDir: `${Quickshell.env("XDG_RUNTIME_DIR") || Paths.cache}/caelestia-clipboard`
    readonly property string pinsDir: `${Paths.data}/pinned-clips`
    readonly property string pinsImagesDir: `${pinsDir}/images`
    readonly property string pinsTextDir: `${pinsDir}/text`
    readonly property string pinsIndexPath: `${pinsDir}/index.json`

    // Tuning constants
    readonly property int maxRuntimeCachedImages: 40
    readonly property int maxConcurrentImageDecodes: 2
    readonly property int maxPreviewTextChars: 16384
    readonly property int maxMemoryTextEntries: 24

    // Internal state
    property var _rawClips: []
    property var _pins: []
    property var _mergedAll: []
    property bool _pinsLoaded: false
    property bool _migratedLegacy: false
    property string _lastRawList: ""

    // Lazy image cache + priority queue
    property var _imagePathMap: ({})
    property var _imageLru: []
    property var _imageQueue: []
    property var _imageInFlight: ({})
    property int _activeImageWorkers: 0

    // Bounded in-memory full-text preview cache (LRU)
    property var _textCache: ({})
    property var _textLru: []
    property int _textReqSeq: 0
    property var _activeTextWorker: null

    signal imageReady(string itemKey, string fileUrl)
    signal imageFailed(string itemKey)
    signal textReady(string itemKey, string fullText, int totalChars, int lineCount, bool truncated)
    signal textFailed(string itemKey)

    // -------------------------------------------------------------------------
    // Classification & formatting helpers
    // -------------------------------------------------------------------------

    function _hex2(n: int): string {
        const clamped = Math.max(0, Math.min(255, Math.round(n)));
        return clamped.toString(16).padStart(2, "0");
    }

    function _rgbToHsl(r: int, g: int, b: int): var {
        const rn = r / 255;
        const gn = g / 255;
        const bn = b / 255;
        const max = Math.max(rn, gn, bn);
        const min = Math.min(rn, gn, bn);
        const l = (max + min) / 2;
        let h = 0;
        let s = 0;
        if (max !== min) {
            const d = max - min;
            s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
            if (max === rn)
                h = (gn - bn) / d + (gn < bn ? 6 : 0);
            else if (max === gn)
                h = (bn - rn) / d + 2;
            else
                h = (rn - gn) / d + 4;
            h *= 60;
        }
        return {
            h: Math.round(h),
            s: Math.round(s * 100),
            l: Math.round(l * 100)
        };
    }

    function _hslToRgb(h: real, s: real, l: real): var {
        const hn = ((h % 360) + 360) % 360;
        const sn = Math.max(0, Math.min(1, s / 100));
        const ln = Math.max(0, Math.min(1, l / 100));
        const c = (1 - Math.abs(2 * ln - 1)) * sn;
        const x = c * (1 - Math.abs((hn / 60) % 2 - 1));
        const m = ln - c / 2;
        let r1 = 0, g1 = 0, b1 = 0;
        if (hn < 60) {
            r1 = c; g1 = x;
        } else if (hn < 120) {
            r1 = x; g1 = c;
        } else if (hn < 180) {
            g1 = c; b1 = x;
        } else if (hn < 240) {
            g1 = x; b1 = c;
        } else if (hn < 300) {
            r1 = x; b1 = c;
        } else {
            r1 = c; b1 = x;
        }
        return {
            r: Math.round((r1 + m) * 255),
            g: Math.round((g1 + m) * 255),
            b: Math.round((b1 + m) * 255)
        };
    }

    function parseColor(text: string): var {
        const t = (text || "").trim();
        if (!t || t.length > 48 || /\n/.test(t))
            return null;

        let r = 0, g = 0, b = 0, a = 1;

        // #RGB, #RGBA, #RRGGBB, #RRGGBBAA
        const hexM = t.match(/^#([0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/);
        if (hexM) {
            const h = hexM[1];
            if (h.length === 3 || h.length === 4) {
                r = parseInt(h[0] + h[0], 16);
                g = parseInt(h[1] + h[1], 16);
                b = parseInt(h[2] + h[2], 16);
                if (h.length === 4)
                    a = parseInt(h[3] + h[3], 16) / 255;
            } else {
                r = parseInt(h.slice(0, 2), 16);
                g = parseInt(h.slice(2, 4), 16);
                b = parseInt(h.slice(4, 6), 16);
                if (h.length === 8)
                    a = parseInt(h.slice(6, 8), 16) / 255;
            }
        } else {
            // rgb() / rgba()
            const rgbM = t.match(/^rgba?\(\s*(\d{1,3})\s*[,\s]\s*(\d{1,3})\s*[,\s]\s*(\d{1,3})(?:\s*[,\/]\s*([\d.]+%?))?\s*\)$/i);
            if (rgbM) {
                r = parseInt(rgbM[1], 10);
                g = parseInt(rgbM[2], 10);
                b = parseInt(rgbM[3], 10);
                if (r > 255 || g > 255 || b > 255)
                    return null;
                if (rgbM[4] !== undefined) {
                    a = rgbM[4].endsWith("%") ? parseFloat(rgbM[4]) / 100 : parseFloat(rgbM[4]);
                    if (isNaN(a) || a < 0 || a > 1)
                        return null;
                }
            } else {
                // hsl() / hsla()
                const hslM = t.match(/^hsla?\(\s*(-?[\d.]+)(?:deg)?\s*[,\s]\s*([\d.]+)%\s*[,\s]\s*([\d.]+)%(?:\s*[,\/]\s*([\d.]+%?))?\s*\)$/i);
                if (!hslM)
                    return null;
                const sVal = parseFloat(hslM[2]);
                const lVal = parseFloat(hslM[3]);
                if (sVal > 100 || lVal > 100)
                    return null;
                const conv = _hslToRgb(parseFloat(hslM[1]), sVal, lVal);
                r = conv.r;
                g = conv.g;
                b = conv.b;
                if (hslM[4] !== undefined) {
                    a = hslM[4].endsWith("%") ? parseFloat(hslM[4]) / 100 : parseFloat(hslM[4]);
                    if (isNaN(a) || a < 0 || a > 1)
                        return null;
                }
            }
        }

        const a255 = Math.round(Math.max(0, Math.min(1, a)) * 255);
        const hasAlpha = a255 < 255;
        const hexCss = hasAlpha
            ? `#${_hex2(r)}${_hex2(g)}${_hex2(b)}${_hex2(a255)}`.toUpperCase()
            : `#${_hex2(r)}${_hex2(g)}${_hex2(b)}`.toUpperCase();
        const qtColor = `#${_hex2(a255)}${_hex2(r)}${_hex2(g)}${_hex2(b)}`;
        const hsl = _rgbToHsl(r, g, b);
        const alphaStr = (Math.round(a * 100) / 100).toString();
        return {
            qtColor: qtColor,
            hex: hexCss,
            rgb: hasAlpha ? `rgba(${r}, ${g}, ${b}, ${alphaStr})` : `rgb(${r}, ${g}, ${b})`,
            hsl: hasAlpha ? `hsla(${hsl.h}, ${hsl.s}%, ${hsl.l}%, ${alphaStr})` : `hsl(${hsl.h}, ${hsl.s}%, ${hsl.l}%)`,
            luminance: (0.299 * r + 0.587 * g + 0.114 * b) / 255
        };
    }

    function parseUrl(text: string): var {
        const t = (text || "").trim();
        if (!t || /\s/.test(t) || t.length > 2048)
            return null;

        let normalized = "";
        if (/^https?:\/\/[^\s/$.?#].[^\s]*$/i.test(t))
            normalized = t;
        else if (/^www\.[a-z0-9-]+(\.[a-z0-9-]+)+(\/[^\s]*)?$/i.test(t))
            normalized = "https://" + t;
        else
            return null;

        const hostMatch = normalized.match(/^https?:\/\/([^\/:?#]+)/i);
        if (!hostMatch)
            return null;

        return {
            url: normalized,
            display: t,
            host: hostMatch[1].replace(/^www\./i, "")
        };
    }

    function looksLikeCode(text: string): bool {
        const t = (text || "").trim();
        if (!t)
            return false;
        if ((t.startsWith("{") && (t.includes(":") || t.includes("\""))) || (t.startsWith("[") && t.includes("{")))
            return true;
        if (/^#!\/|^\s*(?:import|export|const|let|var|function|class|def|async|fn|pub|struct|enum|interface|type|SELECT|INSERT|UPDATE|DELETE|CREATE|FROM|RUN|sudo|git|pacman|paru|cmake|systemctl|hyprctl|docker|curl|ssh)\b/.test(t))
            return true;
        if (/^<[a-zA-Z][\w:-]*(\s|>)/.test(t))
            return true;
        if (/(?:=>|::|&&|\|\||->|\$\(|\{\s*\n|;\s*$)/.test(t))
            return true;
        if (/^(\/[\w.-]+){2,}(\s|$)/.test(t))
            return true;
        return false;
    }

    function _sanitizeExt(fmt: string): string {
        const clean = (fmt || "png").toLowerCase().replace(/[^a-z0-9]/g, "");
        if (clean === "jpeg")
            return "jpg";
        return clean || "png";
    }

    function _mimeForFormat(fmt: string): string {
        const f = (fmt || "png").toLowerCase();
        if (f === "jpg" || f === "jpeg")
            return "image/jpeg";
        if (f === "webp")
            return "image/webp";
        if (f === "gif")
            return "image/gif";
        if (f === "bmp")
            return "image/bmp";
        if (f === "svg")
            return "image/svg+xml";
        if (f === "ico")
            return "image/x-icon";
        if (f === "tiff" || f === "tif")
            return "image/tiff";
        if (f === "avif")
            return "image/avif";
        return "image/png";
    }

    function _classifyEntry(base: var): var {
        const preview = base.preview || "";
        const isImage = !!base.isImage;

        if (isImage) {
            const fmt = (base.imageFormat || "png").toLowerCase();
            const fmtUpper = fmt === "jpeg" ? "JPEG" : fmt.toUpperCase();
            const w = base.imageWidth || 0;
            const h = base.imageHeight || 0;
            const dims = (w > 0 && h > 0) ? `${w}×${h}` : "";
            const sizeLabel = base.imageSizeLabel || "";
            return {
                key: base.key,
                clipId: base.clipId,
                pinId: base.pinId || "",
                isPinned: !!base.isPinned,
                rawLine: base.rawLine || "",
                preview: preview,
                kind: "image",
                isImage: true,
                imageFormat: fmt,
                imageSizeLabel: sizeLabel,
                imageDims: dims,
                imageWidth: w,
                imageHeight: h,
                imagePath: base.imagePath || "",
                title: dims ? `${fmtUpper} · ${dims}` : `${fmtUpper} Image`,
                subtitle: sizeLabel || fmtUpper,
                charCount: 0,
                colorInfo: null,
                urlInfo: null,
                fingerprint: base.fingerprint || `img:${fmt}:${sizeLabel}:${dims}`
            };
        }

        const cleanLine = preview.replace(/\s+/g, " ").trim();
        const colorInfo = parseColor(preview);
        const urlInfo = colorInfo ? null : parseUrl(preview);
        const isCode = !colorInfo && !urlInfo && looksLikeCode(preview);
        const kind = colorInfo ? "color" : (urlInfo ? "url" : (isCode ? "code" : "text"));

        const charCount = base.charCount > 0 ? base.charCount : preview.length;
        const maybeClipped = !base.isPinned && preview.length >= 98;
        const countLabel = maybeClipped ? `${charCount}+ chars` : `${charCount} ${charCount === 1 ? "char" : "chars"}`;

        let title = cleanLine || "(Empty)";
        let subtitle = countLabel;
        if (colorInfo) {
            title = cleanLine;
            subtitle = `Color · ${colorInfo.hex}`;
        } else if (urlInfo) {
            title = urlInfo.display.replace(/^https?:\/\/(www\.)?/i, "");
            subtitle = `Link · ${urlInfo.host}`;
        } else if (isCode) {
            subtitle = `Code · ${countLabel}`;
        }

        return {
            key: base.key,
            clipId: base.clipId,
            pinId: base.pinId || "",
            isPinned: !!base.isPinned,
            rawLine: base.rawLine || "",
            preview: preview,
            kind: kind,
            isImage: false,
            imageFormat: "",
            imageSizeLabel: "",
            imageDims: "",
            imageWidth: 0,
            imageHeight: 0,
            imagePath: "",
            title: title,
            subtitle: subtitle,
            charCount: charCount,
            colorInfo: colorInfo,
            urlInfo: urlInfo,
            fingerprint: base.fingerprint || `txt:${preview}`
        };
    }

    function _parseCliphistLine(line: string): var {
        if (!line)
            return null;
        const tabIdx = line.indexOf("\t");
        if (tabIdx <= 0)
            return null;

        const id = parseInt(line.slice(0, tabIdx), 10);
        if (isNaN(id))
            return null;

        const preview = line.slice(tabIdx + 1);
        const binMatch = preview.match(/^\[\[ binary data ([\d.]+\s*[A-Za-z]+)\s+([a-zA-Z0-9+._-]+)(?:\s+(\d+)x(\d+))?\s*\]\]$/);
        const imageFormats = ["png", "jpeg", "jpg", "webp", "gif", "bmp", "tiff", "tif", "avif", "ico", "svg"];

        if (binMatch && imageFormats.indexOf(binMatch[2].toLowerCase()) !== -1) {
            return _classifyEntry({
                key: `clip:${id}`,
                clipId: id,
                pinId: "",
                isPinned: false,
                rawLine: line,
                preview: preview,
                isImage: true,
                imageFormat: binMatch[2].toLowerCase(),
                imageSizeLabel: binMatch[1].trim(),
                imageWidth: binMatch[3] ? parseInt(binMatch[3], 10) : 0,
                imageHeight: binMatch[4] ? parseInt(binMatch[4], 10) : 0,
                imagePath: "",
                charCount: 0
            });
        }

        return _classifyEntry({
            key: `clip:${id}`,
            clipId: id,
            pinId: "",
            isPinned: false,
            rawLine: line,
            preview: preview,
            isImage: false,
            charCount: preview.length
        });
    }

    function _recomputeCounts(): void {
        const combined = [];
        const pinnedClipIds = new Set();
        const pinnedTextFingerprints = new Set();

        for (let i = 0; i < root._pins.length; i++) {
            const p = root._pins[i];
            combined.push(p);
            if (p.clipId > 0)
                pinnedClipIds.add(p.clipId);
            if (!p.isImage && p.fingerprint)
                pinnedTextFingerprints.add(p.fingerprint);
        }

        for (let i = 0; i < root._rawClips.length; i++) {
            const c = root._rawClips[i];
            if (pinnedClipIds.has(c.clipId))
                continue;
            if (!c.isImage && c.fingerprint && pinnedTextFingerprints.has(c.fingerprint))
                continue;
            combined.push(c);
        }

        root._mergedAll = combined;

        let imgs = 0;
        let txts = 0;
        let pins = 0;
        for (let i = 0; i < combined.length; i++) {
            const it = combined[i];
            if (it.isPinned)
                pins++;
            if (it.isImage)
                imgs++;
            else
                txts++;
        }
        root.totalCount = combined.length;
        root.pinnedCount = pins;
        root.imageCount = imgs;
        root.textCount = txts;
    }

    // -------------------------------------------------------------------------
    // Public query API (cached-first, zero allocations wasted)
    // -------------------------------------------------------------------------

    function getItems(filter: string, searchQuery: string): var {
        // Explicit reactive dependency
        const _rev = root.revision;
        void _rev;

        const combined = root._mergedAll;
        const f = filter || "all";
        const q = (searchQuery || "").trim().toLowerCase();

        if (f === "all" && !q)
            return combined;

        const out = [];
        for (let i = 0; i < combined.length; i++) {
            const item = combined[i];
            if (f === "pinned" && !item.isPinned)
                continue;
            if (f === "images" && !item.isImage)
                continue;
            if (f === "text" && item.isImage)
                continue;

            if (q) {
                const match = item.title.toLowerCase().includes(q)
                    || item.preview.toLowerCase().includes(q)
                    || item.subtitle.toLowerCase().includes(q)
                    || item.kind.includes(q)
                    || (item.imageFormat && item.imageFormat.includes(q))
                    || (item.urlInfo && item.urlInfo.host.toLowerCase().includes(q));
                if (!match)
                    continue;
            }
            out.push(item);
        }
        return out;
    }

    // -------------------------------------------------------------------------
    // Indestructible pins persistence (~/.local/share/caelestia/pinned-clips/)
    // -------------------------------------------------------------------------

    function _loadPins(): void {
        if (root._pinsLoaded)
            return;
        root._pinsLoaded = true;

        if (!CUtils.fileExists(root.pinsIndexPath)) {
            root._pins = [];
            return;
        }

        try {
            const raw = CUtils.readFile(root.pinsIndexPath);
            if (!raw) {
                root._pins = [];
                return;
            }
            const data = JSON.parse(raw);
            root._migratedLegacy = !!data.migratedLegacy;
            const list = Array.isArray(data.pins) ? data.pins : [];
            const hydrated = [];
            for (let i = 0; i < list.length; i++) {
                const p = list[i];
                if (!p || !p.pinId)
                    continue;
                const imgPath = p.isImage && p.imageFile ? `${root.pinsImagesDir}/${p.imageFile}` : "";
                if (p.isImage && imgPath && !CUtils.fileExists(imgPath))
                    continue;
                hydrated.push(_classifyEntry({
                    key: `pin:${p.pinId}`,
                    clipId: typeof p.clipId === "number" ? p.clipId : -1,
                    pinId: p.pinId,
                    isPinned: true,
                    rawLine: "",
                    preview: p.preview || "",
                    isImage: !!p.isImage,
                    imageFormat: p.imageFormat || "png",
                    imageSizeLabel: p.imageSizeLabel || "",
                    imageWidth: p.imageWidth || 0,
                    imageHeight: p.imageHeight || 0,
                    imagePath: imgPath,
                    charCount: p.charCount || (p.preview ? p.preview.length : 0),
                    fingerprint: p.fingerprint || ""
                }));
            }
            root._pins = hydrated;
        } catch (e) {
            console.warn("Clipboard: failed to parse pinned-clips index:", e);
            root._pins = [];
        }
    }

    function _savePins(): void {
        CUtils.mkdirp(root.pinsDir);
        const serialized = [];
        for (let i = 0; i < root._pins.length; i++) {
            const p = root._pins[i];
            const imageFile = p.isImage && p.imagePath ? p.imagePath.split("/").pop() : "";
            serialized.push({
                pinId: p.pinId,
                clipId: p.clipId,
                isImage: p.isImage,
                preview: p.preview,
                imageFormat: p.imageFormat,
                imageSizeLabel: p.imageSizeLabel,
                imageWidth: p.imageWidth,
                imageHeight: p.imageHeight,
                imageFile: imageFile,
                charCount: p.charCount,
                fingerprint: p.fingerprint
            });
        }
        const payload = JSON.stringify({
            version: 1,
            migratedLegacy: root._migratedLegacy,
            pins: serialized
        }, null, 2);
        CUtils.writeFile(root.pinsIndexPath, payload);
    }

    function _migrateLegacyFavourites(): void {
        if (root._migratedLegacy)
            return;
        root._migratedLegacy = true;

        const legacyIds = GlobalConfig.launcher.favouriteClips || [];
        if (!legacyIds.length) {
            if (root._pins.length > 0)
                _savePins();
            return;
        }

        const idSet = new Set(legacyIds.map(String));
        const existingClipIds = new Set(root._pins.map(p => String(p.clipId)));
        let migratedAny = false;

        for (let i = 0; i < root._rawClips.length; i++) {
            const clip = root._rawClips[i];
            if (idSet.has(String(clip.clipId)) && !existingClipIds.has(String(clip.clipId))) {
                migratedAny = true;
                _snapshotAndPin(clip, true);
            }
        }

        if (!migratedAny)
            _savePins();
    }

    function _snapshotAndPin(item: var, silent: bool): void {
        if (!item || item.isPinned)
            return;

        const pinId = `p_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
        CUtils.mkdirp(root.pinsImagesDir);
        CUtils.mkdirp(root.pinsTextDir);

        if (item.isImage) {
            const ext = _sanitizeExt(item.imageFormat);
            const targetPath = `${root.pinsImagesDir}/${pinId}.${ext}`;
            const cachedUrl = getCachedImageUrl(item);

            const finishImagePin = () => {
                const pinned = _classifyEntry({
                    key: `pin:${pinId}`,
                    clipId: item.clipId,
                    pinId: pinId,
                    isPinned: true,
                    rawLine: "",
                    preview: item.preview,
                    isImage: true,
                    imageFormat: item.imageFormat,
                    imageSizeLabel: item.imageSizeLabel,
                    imageWidth: item.imageWidth,
                    imageHeight: item.imageHeight,
                    imagePath: targetPath,
                    charCount: 0,
                    fingerprint: item.fingerprint
                });
                root._pins = [pinned, ...root._pins];
                _savePins();
                _recomputeCounts();
                root.revision++;
                if (!silent)
                    Toaster.toast(qsTr("Pinned"), pinned.title, "keep");
            };

            if (cachedUrl) {
                const srcPath = cachedUrl.replace(/^file:\/\//, "");
                if (CUtils.copyFile(Qt.resolvedUrl(`file://${srcPath}`), Qt.resolvedUrl(`file://${targetPath}`), true)) {
                    finishImagePin();
                    return;
                }
            }

            if (item.clipId > 0) {
                const proc = pinHelperComponent.createObject(root, {
                    command: [
                        "sh", "-c",
                        "mkdir -p \"$1\" && cliphist decode \"$2\" > \"$3.tmp\" 2>/dev/null && [ -s \"$3.tmp\" ] && mv -f \"$3.tmp\" \"$3\" || { rm -f \"$3.tmp\"; exit 1; }",
                        "_", root.pinsImagesDir, String(item.clipId), targetPath
                    ],
                    doneCallback: ok => {
                        if (ok)
                            finishImagePin();
                        else if (!silent)
                            Toaster.toast(qsTr("Pin failed"), qsTr("Could not decode image"), "error", Toast.Error);
                    }
                });
                proc.running = true;
            }
            return;
        }

        // Text pin: snapshot full decoded text into pinsTextDir/<pinId>.txt
        const txtPath = `${root.pinsTextDir}/${pinId}.txt`;
        const finishTextPin = charLen => {
            const pinned = _classifyEntry({
                key: `pin:${pinId}`,
                clipId: item.clipId,
                pinId: pinId,
                isPinned: true,
                rawLine: "",
                preview: item.preview,
                isImage: false,
                charCount: charLen > 0 ? charLen : item.charCount,
                fingerprint: item.fingerprint
            });
            root._pins = [pinned, ...root._pins];
            _savePins();
            _recomputeCounts();
            root.revision++;
            if (!silent)
                Toaster.toast(qsTr("Pinned"), pinned.title, "keep");
        };

        if (item.clipId > 0) {
            const proc = pinHelperComponent.createObject(root, {
                command: [
                    "sh", "-c",
                    "mkdir -p \"$1\" && cliphist decode \"$2\" > \"$3.tmp\" 2>/dev/null && mv -f \"$3.tmp\" \"$3\" || { rm -f \"$3.tmp\"; exit 1; }",
                    "_", root.pinsTextDir, String(item.clipId), txtPath
                ],
                doneCallback: ok => {
                    if (ok) {
                        const saved = CUtils.readFile(txtPath);
                        finishTextPin(saved ? saved.length : item.charCount);
                    } else if (!silent) {
                        Toaster.toast(qsTr("Pin failed"), qsTr("Could not decode entry"), "error", Toast.Error);
                    }
                }
            });
            proc.running = true;
        } else {
            CUtils.writeFile(txtPath, item.preview || "");
            finishTextPin((item.preview || "").length);
        }
    }

    function togglePin(item: var): void {
        if (!item)
            return;
        _loadPins();

        if (item.isPinned) {
            const idx = root._pins.findIndex(p => p.pinId === item.pinId);
            if (idx !== -1) {
                const removed = root._pins[idx];
                const next = root._pins.slice();
                next.splice(idx, 1);
                root._pins = next;

                if (removed.isImage && removed.imagePath)
                    CUtils.deleteFile(Qt.resolvedUrl(`file://${removed.imagePath}`));
                if (!removed.isImage && removed.pinId)
                    CUtils.deleteFile(Qt.resolvedUrl(`file://${root.pinsTextDir}/${removed.pinId}.txt`));

                delete root._textCache[removed.key];
                _savePins();
                _recomputeCounts();
                root.revision++;
                Toaster.toast(qsTr("Unpinned"), removed.title, "keep_off");
            }
            return;
        }

        _snapshotAndPin(item, false);
    }

    // -------------------------------------------------------------------------
    // Cached-first cliphist list fetch
    // -------------------------------------------------------------------------

    function reload(): void {
        const hadPins = root._pinsLoaded;
        _loadPins();
        if (!hadPins && root._pins.length > 0) {
            _recomputeCounts();
            root.revision++;
        }
        if (!listProcess.running)
            listProcess.running = true;
    }

    Process {
        id: listProcess

        running: false
        command: ["sh", "-c", "command -v cliphist >/dev/null 2>&1 || exit 127; exec cliphist list"]

        stdout: StdioCollector {
            onStreamFinished: {
                root.available = true;
                const raw = text;
                if (root.loaded && raw === root._lastRawList)
                    return;

                root._lastRawList = raw;
                const parsed = [];
                const lines = raw.split("\n");
                for (let i = 0; i < lines.length; i++) {
                    const entry = root._parseCliphistLine(lines[i]);
                    if (entry)
                        parsed.push(entry);
                }

                root._rawClips = parsed;
                root.loaded = true;
                root._migrateLegacyFavourites();
                root._recomputeCounts();
                root.revision++;
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 127) {
                root.available = false;
                root.loaded = true;
                root._recomputeCounts();
                root.revision++;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Lazy on-demand image decoding (concurrency = 2, priority queue, LRU 40)
    // -------------------------------------------------------------------------

    function getCachedImageUrl(item: var): string {
        if (!item || !item.isImage)
            return "";

        if (item.isPinned && item.imagePath) {
            return CUtils.fileExists(item.imagePath) ? `file://${item.imagePath}` : "";
        }

        if (item.clipId <= 0)
            return "";

        const existing = root._imagePathMap[item.clipId];
        if (existing && CUtils.fileExists(existing))
            return `file://${existing}`;

        const ext = _sanitizeExt(item.imageFormat);
        const path = `${root.runtimeCacheDir}/${item.clipId}.${ext}`;
        if (CUtils.fileExists(path)) {
            root._imagePathMap[item.clipId] = path;
            _touchImageLru(item.clipId, path);
            return `file://${path}`;
        }
        return "";
    }

    function _touchImageLru(clipId: int, path: string): void {
        const lru = root._imageLru;
        const idx = lru.indexOf(clipId);
        if (idx !== -1)
            lru.splice(idx, 1);
        lru.push(clipId);

        while (lru.length > root.maxRuntimeCachedImages) {
            const evictId = lru.shift();
            const evictPath = root._imagePathMap[evictId];
            if (evictPath) {
                CUtils.deleteFile(Qt.resolvedUrl(`file://${evictPath}`));
                delete root._imagePathMap[evictId];
            }
        }
    }

    function requestImage(item: var, highPriority: bool): string {
        if (!item || !item.isImage)
            return "";

        const cached = getCachedImageUrl(item);
        if (cached)
            return cached;

        if (item.clipId <= 0) {
            root.imageFailed(item.key);
            return "";
        }

        if (root._imageInFlight[item.clipId])
            return "";

        const ext = _sanitizeExt(item.imageFormat);
        const targetPath = `${root.runtimeCacheDir}/${item.clipId}.${ext}`;

        // Deduplicate in queue; promote to front if highPriority
        const q = root._imageQueue;
        for (let i = 0; i < q.length; i++) {
            if (q[i].clipId === item.clipId) {
                if (highPriority && i > 0) {
                    const job = q.splice(i, 1)[0];
                    q.unshift(job);
                }
                _pumpImageQueue();
                return "";
            }
        }

        const job = {
            key: item.key,
            clipId: item.clipId,
            path: targetPath
        };
        if (highPriority)
            q.unshift(job);
        else
            q.push(job);

        // Keep queue bounded so rapid scrolling never builds stale work
        while (q.length > 24)
            q.pop();

        _pumpImageQueue();
        return "";
    }

    function _pumpImageQueue(): void {
        const workers = [imageWorker0, imageWorker1];
        for (let w = 0; w < workers.length; w++) {
            const worker = workers[w];
            if (worker.busy)
                continue;

            while (root._imageQueue.length > 0) {
                const job = root._imageQueue.shift();
                if (root._imageInFlight[job.clipId])
                    continue;

                if (CUtils.fileExists(job.path)) {
                    root._imagePathMap[job.clipId] = job.path;
                    _touchImageLru(job.clipId, job.path);
                    root.imageReady(job.key, `file://${job.path}`);
                    continue;
                }

                root._imageInFlight[job.clipId] = true;
                worker.startJob(job.key, job.clipId, job.path);
                break;
            }
        }
    }

    component ImageDecodeWorker: Process {
        id: workerProc

        property bool busy: false
        property string jobKey: ""
        property int jobClipId: -1
        property string jobPath: ""

        function startJob(key: string, clipId: int, path: string): void {
            busy = true;
            jobKey = key;
            jobClipId = clipId;
            jobPath = path;
            command = [
                "sh", "-c",
                "mkdir -p -m 700 \"$1\" && cliphist decode \"$2\" > \"$3.tmp\" 2>/dev/null && [ -s \"$3.tmp\" ] && mv -f \"$3.tmp\" \"$3\" || { rm -f \"$3.tmp\"; exit 1; }",
                "_", root.runtimeCacheDir, String(clipId), path
            ];
            running = true;
        }

        onExited: (exitCode, exitStatus) => {
            const key = workerProc.jobKey;
            const clipId = workerProc.jobClipId;
            const path = workerProc.jobPath;

            delete root._imageInFlight[clipId];
            workerProc.busy = false;
            workerProc.jobKey = "";
            workerProc.jobClipId = -1;
            workerProc.jobPath = "";

            if (exitCode === 0 && CUtils.fileExists(path)) {
                root._imagePathMap[clipId] = path;
                root._touchImageLru(clipId, path);
                root.imageReady(key, `file://${path}`);
            } else {
                root.imageFailed(key);
            }

            root._pumpImageQueue();
        }
    }

    ImageDecodeWorker {
        id: imageWorker0
    }

    ImageDecodeWorker {
        id: imageWorker1
    }

    Component {
        id: pinHelperComponent

        Process {
            id: helperProc

            property var doneCallback: null

            onExited: (exitCode, exitStatus) => {
                const cb = helperProc.doneCallback;
                helperProc.doneCallback = null;
                if (typeof cb === "function")
                    cb(exitCode === 0);
                Qt.callLater(() => {
                    if (helperProc)
                        helperProc.destroy();
                });
            }
        }
    }

    // -------------------------------------------------------------------------
    // Lazy full-text preview decode (sequence-guarded worker, bounded LRU cache)
    // -------------------------------------------------------------------------

    function _storeTextCache(key: string, fullText: string): var {
        const totalChars = fullText.length;
        const lineCount = fullText ? fullText.split("\n").length : 0;
        const truncated = totalChars > root.maxPreviewTextChars;
        const display = truncated ? fullText.slice(0, root.maxPreviewTextChars) : fullText;

        const entry = {
            text: display,
            totalChars: totalChars,
            lineCount: lineCount,
            truncated: truncated
        };

        root._textCache[key] = entry;
        const idx = root._textLru.indexOf(key);
        if (idx !== -1)
            root._textLru.splice(idx, 1);
        root._textLru.push(key);
        while (root._textLru.length > root.maxMemoryTextEntries) {
            const evictKey = root._textLru.shift();
            delete root._textCache[evictKey];
        }
        return entry;
    }

    function getCachedText(item: var): var {
        if (!item || item.isImage)
            return null;

        if (root._textCache[item.key])
            return root._textCache[item.key];

        if (item.isPinned && item.pinId) {
            const txtPath = `${root.pinsTextDir}/${item.pinId}.txt`;
            if (CUtils.fileExists(txtPath)) {
                const raw = CUtils.readFile(txtPath);
                return _storeTextCache(item.key, raw);
            }
            return _storeTextCache(item.key, item.preview || "");
        }

        return null;
    }

    function requestFullText(item: var): void {
        if (!item || item.isImage)
            return;

        const cached = getCachedText(item);
        if (cached) {
            root.textReady(item.key, cached.text, cached.totalChars, cached.lineCount, cached.truncated);
            return;
        }

        if (item.clipId <= 0) {
            const fallback = _storeTextCache(item.key, item.preview || "");
            root.textReady(item.key, fallback.text, fallback.totalChars, fallback.lineCount, fallback.truncated);
            return;
        }

        const seq = ++root._textReqSeq;
        if (root._activeTextWorker) {
            root._activeTextWorker.running = false;
            root._activeTextWorker = null;
        }

        const worker = textWorkerComponent.createObject(root, {
            reqSeq: seq,
            reqKey: item.key,
            command: ["cliphist", "decode", String(item.clipId)]
        });
        root._activeTextWorker = worker;
        worker.running = true;
    }

    Component {
        id: textWorkerComponent

        Process {
            id: txtProc

            property int reqSeq: 0
            property string reqKey: ""
            property bool streamDelivered: false

            stdout: StdioCollector {
                onStreamFinished: {
                    txtProc.streamDelivered = true;
                    if (txtProc.reqSeq !== root._textReqSeq)
                        return;
                    const entry = root._storeTextCache(txtProc.reqKey, text);
                    root.textReady(txtProc.reqKey, entry.text, entry.totalChars, entry.lineCount, entry.truncated);
                }
            }

            onExited: (exitCode, exitStatus) => {
                if (root._activeTextWorker === txtProc)
                    root._activeTextWorker = null;
                if (txtProc.reqSeq === root._textReqSeq && exitCode !== 0 && !txtProc.streamDelivered)
                    root.textFailed(txtProc.reqKey);
                Qt.callLater(() => {
                    if (txtProc)
                        txtProc.destroy();
                });
            }
        }
    }

    // -------------------------------------------------------------------------
    // Actions: Copy, Auto-Paste, Delete, Clear Unpinned, Open URL
    // -------------------------------------------------------------------------

    function _buildCopyShell(item: var): var {
        if (item.isPinned && item.isImage && item.imagePath && CUtils.fileExists(item.imagePath)) {
            return {
                script: "wl-copy --type \"$1\" < \"$2\"",
                args: [_mimeForFormat(item.imageFormat), item.imagePath]
            };
        }
        if (item.isPinned && !item.isImage && item.pinId) {
            const txtPath = `${root.pinsTextDir}/${item.pinId}.txt`;
            if (CUtils.fileExists(txtPath)) {
                return {
                    script: "wl-copy < \"$1\"",
                    args: [txtPath]
                };
            }
        }
        if (item.clipId > 0) {
            return {
                script: "cliphist decode \"$1\" | wl-copy",
                args: [String(item.clipId)]
            };
        }
        return null;
    }

    function copyItem(item: var): void {
        if (!item)
            return;
        const spec = _buildCopyShell(item);
        if (spec) {
            Quickshell.execDetached(["sh", "-c", spec.script, "_"].concat(spec.args));
        } else if (!item.isImage) {
            Quickshell.clipboardText = item.preview || "";
        }
        Toaster.toast(qsTr("Copied to clipboard"), item.title, item.isImage ? "image" : "content_paste");
    }

    function copyTextDirect(text: string, label: string): void {
        if (!text)
            return;
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "_", text]);
        Toaster.toast(qsTr("Copied to clipboard"), label || text, "content_copy");
    }

    function pasteItem(item: var): void {
        if (!item)
            return;
        const spec = _buildCopyShell(item);
        if (!spec)
            return;

        // Terminal-aware paste after launcher closes and focus returns to active app.
        // Prefers wtype (Wayland virtual keyboard, compositor-agnostic), falls back to hyprctl sendshortcut.
        const pasteSnippet = [
            "sleep 0.16",
            "is_term=0",
            "if command -v hyprctl >/dev/null 2>&1 && [ -n \"$HYPRLAND_INSTANCE_SIGNATURE\" ]; then",
            "  cls=$(hyprctl activewindow -j 2>/dev/null | sed -n 's/.*\"class\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p' | head -n 1 | tr '[:upper:]' '[:lower:]')",
            "  case \"$cls\" in *kitty*|*foot*|*alacritty*|*wezterm*|*ghostty*|*konsole*|*terminator*|*tilix*|*urxvt*|*xterm*|*rio*|*warp*) is_term=1 ;; esac",
            "fi",
            "if command -v wtype >/dev/null 2>&1; then",
            "  if [ \"$is_term\" -eq 1 ]; then wtype -M ctrl -M shift -k v -m shift -m ctrl; else wtype -M ctrl -k v -m ctrl; fi",
            "elif command -v hyprctl >/dev/null 2>&1 && [ -n \"$HYPRLAND_INSTANCE_SIGNATURE\" ]; then",
            "  if [ \"$is_term\" -eq 1 ]; then hyprctl dispatch sendshortcut 'CTRL SHIFT, v, activewindow'; else hyprctl dispatch sendshortcut 'CTRL, v, activewindow'; fi",
            "fi"
        ].join("\n");

        const fullScript = `${spec.script} && (\n${pasteSnippet}\n)`;
        Quickshell.execDetached(["sh", "-c", fullScript, "_"].concat(spec.args));
    }

    function deleteItem(item: var): bool {
        if (!item)
            return false;

        if (item.isPinned) {
            Toaster.toast(qsTr("Pinned item protected"), qsTr("Unpin first to delete"), "keep", Toast.Info);
            return false;
        }

        if (item.clipId <= 0)
            return false;

        // Optimistically remove from cached list for instant feedback
        const clipId = item.clipId;
        root._rawClips = root._rawClips.filter(c => c.clipId !== clipId);
        root._lastRawList = "";

        // Purge any cached preview data for this item
        delete root._textCache[item.key];
        const cachedPath = root._imagePathMap[clipId];
        if (cachedPath) {
            CUtils.deleteFile(Qt.resolvedUrl(`file://${cachedPath}`));
            delete root._imagePathMap[clipId];
        }
        const lruIdx = root._imageLru.indexOf(clipId);
        if (lruIdx !== -1)
            root._imageLru.splice(lruIdx, 1);

        Quickshell.execDetached([
            "sh", "-c",
            "printf '%s\\n' \"$1\" | cliphist delete",
            "_", item.rawLine || `${clipId}\t`
        ]);

        _recomputeCounts();
        root.revision++;
        return true;
    }

    function clearUnpinned(): void {
        // Decouple persisted pins from wiped cliphist IDs so future IDs never collide
        if (root._pins.length > 0) {
            const detached = [];
            for (let i = 0; i < root._pins.length; i++) {
                const p = root._pins[i];
                detached.push(Object.assign({}, p, { clipId: -1 }));
            }
            root._pins = detached;
            _savePins();
        }

        root._rawClips = [];
        root._lastRawList = "";
        root._textCache = ({});
        root._textLru = [];
        root._imagePathMap = ({});
        root._imageLru = [];
        root._imageQueue = [];

        Quickshell.execDetached([
            "sh", "-c",
            "cliphist wipe && rm -rf \"$1\"",
            "_", root.runtimeCacheDir
        ]);

        _recomputeCounts();
        root.revision++;
        Toaster.toast(qsTr("History cleared"), qsTr("Unpinned clipboard entries removed"), "delete_sweep");
    }

    function openUrl(url: string): void {
        if (!url)
            return;
        Quickshell.execDetached(["xdg-open", url]);
    }
}
