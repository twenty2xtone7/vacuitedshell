pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.Images

QtObject {
    id: root

    signal imageReady(int clipId)

    property var items: []
    property var imageVersions: ({})
    property var activeDecoders: ({})

    readonly property string imageCacheDir: "/tmp/caelestia-clipboard"

    property Process fetcher: Process {
        running: false
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const result = [];
                const output = String(text ?? "").trim();
                const lines = output ? output.split("\n") : [];

                for (let i = 0; i < lines.length; i++) {
                    const line = String(lines[i] ?? "");
                    if (!line)
                        continue;

                    const match = line.match(/^(\d+)\t(.+)/);
                    if (!match)
                        continue;

                    const preview = match[2].trim();
                    result.push({
                        id: parseInt(match[1]),
                        preview,
                        isImage: /^\[\[ binary data .*\b(?:png|jpe?g|webp|gif|bmp)\b \d+x\d+ \]\]$/i.test(preview)
                    });
                }

                root.items = result;
                preloadImages();
            }
        }
    }

    function reload(): void {
        if (!fetcher.running)
            fetcher.running = true;
    }

    function preloadImages(): void {
        for (const item of items) {
            if (item.isImage && item.id)
                ensureImageCached(item.id);
        }
    }

    function getSortedItems(): var {
        if (!items.length)
            return [];
        const favClips = new Set((GlobalConfig.launcher.favouriteClips || []).map(String));
        const favs = [];
        const rest = [];
        for (const item of items) {
            if (favClips.has(String(item.id))) {
                favs.push(item);
            } else {
                rest.push(item);
            }
        }
        return [...favs, ...rest];
    }

    function getImagePath(clipId: int): string {
        return imageCacheDir + "/" + clipId + ".png";
    }

    function imageVersion(clipId: int): int {
        return Number(imageVersions[String(clipId)] ?? 0);
    }

    function imageSource(clipId: int): string {
        if (!clipId)
            return "";
        return "file://" + getImagePath(clipId) + "?v=" + imageVersion(clipId);
    }

    function ensureImageCached(id: int, onReady: var): void {
        const clipId = Number(id);
        if (!Number.isInteger(clipId) || clipId <= 0)
            return;

        const key = String(clipId);
        if (activeDecoders[key])
            return;

        const decoder = imageDecoder.createObject(root, {
            clipId,
            callback: onReady
        });
        if (!decoder)
            return;

        activeDecoders = Object.assign({}, activeDecoders, { [key]: decoder });
        decoder.running = true;
    }

    property Component imageDecoder: Component {
        Process {
            required property int clipId
            property var callback

            command: ["sh", "-c", "set -eu; mkdir -p -- \"$2\"; tmp=\"$2/.${1}.tmp.$$\"; trap 'rm -f -- \"$tmp\"' EXIT; cliphist decode \"$1\" > \"$tmp\"; test -s \"$tmp\"; mv -f -- \"$tmp\" \"$2/${1}.png\"", "clipboard-preview", String(clipId), root.imageCacheDir]

            onExited: (exitCode) => {
                const key = String(clipId);
                const nextDecoders = Object.assign({}, root.activeDecoders);
                delete nextDecoders[key];
                root.activeDecoders = nextDecoders;

                if (exitCode === 0) {
                    root.imageVersions = Object.assign({}, root.imageVersions, {
                        [key]: root.imageVersion(clipId) + 1
                    });
                    root.imageReady(clipId);
                    if (typeof callback === "function")
                        callback(root.getImagePath(clipId));
                } else {
                    console.warn("Clipboard image decode failed for entry", clipId, "with exit code", exitCode);
                }
                destroy();
            }
        }
    }
}
