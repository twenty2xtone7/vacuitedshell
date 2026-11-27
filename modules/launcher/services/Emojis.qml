pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config

QtObject {
    id: root

    property var items: []
    property var frequencies: ({})
    property bool _loaded: false

    property Process reader: Process {
        running: false
        command: ["caelestia", "emoji", "-p"]
        stdout: StdioCollector {
            onStreamFinished: {
                const result = [];
                const output = String(text ?? "").trim();
                const lines = output ? output.split("\n") : [];

                for (let i = 0; i < lines.length; i++) {
                    const line = String(lines[i] ?? "").trim();
                    if (!line)
                        continue;

                    const spaceIdx = line.indexOf(" ");
                    if (spaceIdx < 0)
                        continue;

                    result.push({
                        char: line.substring(0, spaceIdx),
                        name: line.substring(spaceIdx + 1).trim()
                    });
                }

                root.items = result;
                root._loaded = true;
            }
        }

        onExited: (exitCode) => {
            if (exitCode !== 0) {
                root.items = [];
                root._loaded = true;
                console.warn("Emoji picker data command failed with exit code", exitCode);
            }
        }
    }

    property Process freqReader: Process {
        running: false
        command: ["sh", "-c", "if [ -f \"$1\" ]; then cat -- \"$1\"; else printf '{}'; fi", "emoji-frequencies", Paths.config + "emoji-frequencies.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(String(text ?? "{}"));
                    root.frequencies = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
                } catch (e) {
                    root.frequencies = {};
                }
            }
        }
    }

    property Process freqWriter: Process {
        running: false
        command: ["python3", "-c", "import json, os\npath = os.environ['EMOJI_FREQUENCIES_PATH']\ndata = json.loads(os.environ['EMOJI_FREQUENCIES_JSON'])\nos.makedirs(os.path.dirname(path), exist_ok=True)\ntmp = path + '.tmp.' + str(os.getpid())\nwith open(tmp, 'w', encoding='utf-8') as f:\n    json.dump(data, f, ensure_ascii=False, indent=2)\n    f.write('\\n')\nos.replace(tmp, path)"]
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
            EMOJI_FREQUENCIES_PATH: Paths.config + "emoji-frequencies.json",
            EMOJI_FREQUENCIES_JSON: JSON.stringify(frequencies)
        };
        freqWriter.running = true;
    }

    function recordUsage(char: string): void {
        frequencies = Object.assign({}, frequencies, {
            [char]: (frequencies[char] || 0) + 1
        });
        saveFrequencies();
    }

    function getSortedItems(): var {
        if (!items.length)
            return [];
        const favEmojis = GlobalConfig.launcher.favouriteEmojis || [];
        const favSet = new Set(favEmojis);
        return [...items].sort((a, b) => {
            const aIsFav = favSet.has(a.char);
            const bIsFav = favSet.has(b.char);
            if (aIsFav !== bIsFav)
                return aIsFav ? -1 : 1;
            const freqA = frequencies[a.char] || 0;
            const freqB = frequencies[b.char] || 0;
            if (freqA !== freqB)
                return freqB - freqA;
            return 0;
        });
    }
}
