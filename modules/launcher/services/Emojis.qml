pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.utils
import "EmojiCategories.js" as EmojiCategories
import "EmojiLabels.js" as EmojiLabels

QtObject {
    id: root

    property var items: []
    property var frequencies: ({})
    property bool _loaded: false
    property var _sortedItems: []
    property int revision: 0

    property var _itemMap: new Map()

    // Categories offered as tabs in the picker. "all" is a browse filter, not a
    // per-item value; every parsed item gets one of the concrete ids below.
    readonly property var categoryDefs: [
        { id: "all", label: qsTr("All") },
        { id: "smileys", label: qsTr("Smileys") },
        { id: "people", label: qsTr("People") },
        { id: "nature", label: qsTr("Nature") },
        { id: "food", label: qsTr("Food") },
        { id: "travel", label: qsTr("Travel") },
        { id: "activities", label: qsTr("Activities") },
        { id: "objects", label: qsTr("Objects") },
        { id: "symbols", label: qsTr("Symbols") },
        { id: "flags", label: qsTr("Flags") },
        { id: "nf", label: qsTr("Nerd Font") }
    ]

    property Process reader: Process {
        running: false
        command: ["caelestia", "emoji", "-p"]
        stdout: StdioCollector {
            onStreamFinished: {
                const result = [];
                const itemMap = new Map();
                const output = String(text ?? "").trim();
                const lines = output ? output.split("\n") : [];

                for (let i = 0; i < lines.length; i++) {
                    const line = String(lines[i] ?? "").trim();
                    if (!line)
                        continue;

                    const spaceIdx = line.indexOf(" ");
                    if (spaceIdx < 0)
                        continue;

                    const char = line.substring(0, spaceIdx);
                    const name = line.substring(spaceIdx + 1).trim();
                    // Lone regional indicators (U+1F1E6..U+1F1FF) are flag
                    // building blocks, not emoji: they render as blank boxes in
                    // every font and are never a valid flag on their own.
                    const cp = char.codePointAt(0);
                    if (char.length === 2 && cp >= 0x1F1E6 && cp <= 0x1F1FF)
                        continue;
                    // `name` is the flat line caelestia prints: emoticons, the
                    // canonical label, then emojibase search tags. Keep all of
                    // it for searching, but show only the canonical label.
                    const label = EmojiLabels.labelFor(char) || name;
                    const entry = {
                        char: char,
                        name: name,
                        label: label,
                        nameLower: name.toLowerCase(),
                        category: categoryFor(char, name)
                    };
                    result.push(entry);
                    if (!itemMap.has(char))
                        itemMap.set(char, entry);
                }

                root.items = result;
                root._itemMap = itemMap;
                root._loaded = true;
                root.updateSortedItems();
            }
        }

        onExited: (exitCode) => {
            if (exitCode !== 0) {
                root.items = [];
                root._itemMap = new Map();
                root._sortedItems = [];
                root._loaded = true;
                root.revision++;
                console.warn("Emoji picker data command failed with exit code", exitCode);
            }
        }
    }

    property Process freqReader: Process {
        running: false
        command: ["sh", "-c", "if [ -f \"$1\" ]; then cat -- \"$1\"; else printf '{}'; fi", "emoji-frequencies", `${Paths.config}/emoji-frequencies.json`]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(String(text ?? "{}"));
                    root.frequencies = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
                } catch (e) {
                    root.frequencies = {};
                }
                root.updateSortedItems();
            }
        }
    }

    property Process freqWriter: Process {
        running: false
        command: ["python3", "-c", "import json, os\npath = os.environ['EMOJI_FREQUENCIES_PATH']\ndata = json.loads(os.environ['EMOJI_FREQUENCIES_JSON'])\nos.makedirs(os.path.dirname(path), exist_ok=True)\ntmp = path + '.tmp.' + str(os.getpid())\nwith open(tmp, 'w', encoding='utf-8') as f:\n    json.dump(data, f, ensure_ascii=False, indent=2)\n    f.write('\\n')\nos.replace(tmp, path)"]
    }

    property Connections favConn: Connections {
        target: GlobalConfig.launcher

        function onFavouriteEmojisChanged(): void {
            root.updateSortedItems();
        }
    }

    // Nerd Font glyph names all carry an `nf-` namespace; everything else is a
    // real emoji and is bucketed by the Unicode-range classifier.
    function categoryFor(char: string, name: string): string {
        if (name.indexOf("nf-") !== -1)
            return "nf";
        return categoryIdForGroup(EmojiCategories.groupFor(EmojiCategories.codePointAt(char)));
    }

    function categoryIdForGroup(group: int): string {
        switch (group) {
        case 0:
            return "smileys";
        case 1:
            return "people";
        case 3:
            return "nature";
        case 4:
            return "food";
        case 5:
            return "travel";
        case 6:
            return "activities";
        case 7:
            return "objects";
        case 8:
            return "symbols";
        case 9:
            return "flags";
        default:
            return "symbols";
        }
    }

    // Browse a category and/or search. `category` "all" (or empty) browses the
    // whole list; `limit` 0 means no cap.
    function getCategoryItems(category: string, search: string, limit = 0): var {
        if (!_loaded)
            reload();

        const list = _sortedItems.length ? _sortedItems : items;
        if (!list.length)
            return [];

        const useCategory = category && category !== "all";
        const trimmed = (search ?? "").trim();
        const tokens = trimmed ? trimmed.toLowerCase().split(/\s+/).filter(Boolean) : [];
        const results = [];
        for (let i = 0; i < list.length; i++) {
            const item = list[i];
            if (useCategory && item.category !== category)
                continue;
            let match = true;
            for (let j = 0; j < tokens.length; j++) {
                const token = tokens[j];
                if (!item.nameLower.includes(token) && !item.char.includes(token)) {
                    match = false;
                    break;
                }
            }
            if (match) {
                results.push(item);
                if (limit > 0 && results.length >= limit)
                    break;
            }
        }
        return results;
    }

    // Warm the list at shell startup so the first picker open has no stall.
    // Idempotent: the reader is guarded by `_loaded`.
    function preload(): void {
        reload();
    }

    function reload(): void {
        if (_loaded)
            return;
        reader.running = true;
        loadFrequencies();
    }

    function loadFrequencies(): void {
        freqReader.running = true;
    }

    function saveFrequencies(): void {
        freqWriter.environment = {
            EMOJI_FREQUENCIES_PATH: `${Paths.config}/emoji-frequencies.json`,
            EMOJI_FREQUENCIES_JSON: JSON.stringify(frequencies)
        };
        freqWriter.running = true;
    }

    function recordUsage(char: string): void {
        frequencies = Object.assign({}, frequencies, {
            [char]: (frequencies[char] || 0) + 1
        });
        saveFrequencies();
        updateSortedItems();
    }

    function updateSortedItems(): void {
        if (!items.length) {
            _sortedItems = [];
            revision++;
            return;
        }

        const favEmojis = GlobalConfig.launcher.favouriteEmojis || [];
        const topChars = new Set();
        const favs = [];

        for (let i = 0; i < favEmojis.length; i++) {
            const ch = favEmojis[i];
            const it = _itemMap.get(ch);
            if (it && !topChars.has(ch)) {
                favs.push(it);
                topChars.add(ch);
            }
        }

        const freqs = [];
        for (const ch in frequencies) {
            if (!topChars.has(ch) && (frequencies[ch] || 0) > 0) {
                const it = _itemMap.get(ch);
                if (it) {
                    freqs.push(it);
                    topChars.add(ch);
                }
            }
        }
        freqs.sort((a, b) => frequencies[b.char] - frequencies[a.char]);

        if (topChars.size === 0) {
            _sortedItems = items;
        } else {
            const rest = [];
            for (let i = 0; i < items.length; i++) {
                if (!topChars.has(items[i].char))
                    rest.push(items[i]);
            }
            _sortedItems = favs.concat(freqs, rest);
        }
        revision++;
    }

    function getSortedItems(limit = 100): var {
        const _rev = revision;
        const list = _sortedItems.length ? _sortedItems : items;
        return limit > 0 ? list.slice(0, limit) : list;
    }

    function query(search: string, limit = 100): var {
        const _rev = revision;
        if (!_loaded)
            reload();

        const list = _sortedItems.length ? _sortedItems : items;
        if (!list.length)
            return [];

        const trimmed = (search ?? "").trim();
        if (!trimmed)
            return list.slice(0, limit);

        const tokens = trimmed.toLowerCase().split(/\s+/).filter(Boolean);
        const results = [];
        for (let i = 0; i < list.length; i++) {
            const item = list[i];
            let match = true;
            for (let j = 0; j < tokens.length; j++) {
                const token = tokens[j];
                if (!item.nameLower.includes(token) && !item.char.includes(token)) {
                    match = false;
                    break;
                }
            }
            if (match) {
                results.push(item);
                if (results.length >= limit)
                    break;
            }
        }
        return results;
    }
}
