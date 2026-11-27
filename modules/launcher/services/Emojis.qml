pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.utils

QtObject {
    id: root

    property var items: []
    property var frequencies: ({})
    property bool _loaded: false
    property var _sortedItems: []
    property int revision: 0

    property var _itemMap: new Map()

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
                    const entry = {
                        char: char,
                        name: name,
                        nameLower: name.toLowerCase()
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
