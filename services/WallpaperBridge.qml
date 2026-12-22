pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.Models
import Caelestia.Scheme
import qs.services
import qs.utils

Singleton {
    id: root

    readonly property string fallback: Wallpapers.defaultWallpaper()
    readonly property list<string> validVideoExtensions: ["mp4", "webm", "mkv", "avi", "mov", "wmv", "flv"]

    property bool enableAnimation: true
    property string cacheBuster: ""
    property string _lastPreviewPath: ""
    property bool _lastCommitUsedFastPath: false
    property string committedWeDir: ""
    property string previewWeDir: ""
    property string storedWeDir: ""
    property string storedTarget: ""
    property bool weDirLoaded: false
    property bool _selfSet: false
    property int selectNonce: 0
    property string lastStaticHoldPath: ""
    property var _thumbCache: ({})
    property var _weTitleCache: ({})
    property var _hashCache: ({})
    property var itemBusters: ({})

    readonly property var weEntries: weWallpapers.entries
    readonly property int totalCount: Wallpapers.model.entries.length + weWallpapers.entries.length

    FileSystemModel {
        id: weWallpapers
        recursive: true
        path: Skwd.workshopDir || Skwd.resolvedWorkshopDir || (Paths.home + "/.local/share/Steam/steamapps/workshop/content/431960")
        filter: FileSystemModel.Files
        nameFilters: ["project.json"]
    }

    // Synced Wallpaper Engine properties proxied to Skwd
    property bool _syncingSkwd: false
    property real weVolume: 0.15
    property bool weSilent: false
    property bool weMuteBehindWindows: false
    property bool weMuteOnOtherAudio: false
    property string weWorkshopDir: ""

    readonly property string current: previewWeDir ? (previewWeDir + "/project.json") : (committedWeDir ? (committedWeDir + "/project.json") : Wallpapers.current)

    function trimCache(cache: var, limit: int): void {
        const keys = Object.keys(cache);
        if (keys.length <= limit)
            return;
        const evict = keys.length - limit;
        for (let i = 0; i < evict; i++)
            delete cache[keys[i]];
    }

    function cleanPath(raw: string): string {
        if (!raw)
            return "";
        let s = String(raw).trim();
        if (s.indexOf("file://") === 0) {
            s = s.substring(7).split(/[?#]/)[0];
            try {
                s = decodeURIComponent(s);
            } catch (e) {}
        }
        return s;
    }

    function deriveWeDir(path: string): string {
        const clean = cleanPath(path);
        if (!clean)
            return "";
        if (clean.endsWith("/project.json"))
            return clean.substring(0, clean.length - 13);
        if (CUtils.fileExists(clean + "/project.json"))
            return clean;
        const dir = clean.substring(0, clean.lastIndexOf('/'));
        if (dir && CUtils.fileExists(dir + "/project.json"))
            return dir;
        const parentDir = dir ? dir.substring(0, dir.lastIndexOf('/')) : "";
        if (parentDir && CUtils.fileExists(parentDir + "/project.json")) {
            try {
                const json = JSON.parse(CUtils.readFile(parentDir + "/project.json"));
                if (json.preview && typeof json.preview === "string") {
                    const expected = parentDir + "/" + json.preview;
                    if (expected === clean)
                        return parentDir;
                }
            } catch (e) {}
        }
        return "";
    }

    function isWorkshopEntry(parentDir: string): bool {
        if (!parentDir)
            return false;
        if (parentDir.includes("steamapps/workshop/content/431960"))
            return true;
        const customDir = Skwd.workshopDir || Skwd.resolvedWorkshopDir;
        return customDir !== "" && (parentDir === customDir || parentDir.startsWith(customDir + "/"));
    }

    function isVideo(path: string): bool {
        if (!path)
            return false;
        const clean = String(path).split(/[?#]/)[0].toLowerCase();
        const index = clean.lastIndexOf(".");
        const ext = index >= 0 ? clean.slice(index + 1) : "";
        return validVideoExtensions.includes(ext);
    }

    function djb2_hash(s: string): string {
        if (!s)
            return "0";
        if (_hashCache[s] !== undefined)
            return _hashCache[s];

        let h = 5381;
        for (let i = 0; i < s.length; i++) {
            h = ((h << 5) + h) + s.charCodeAt(i);
            h |= 0;
        }
        const res = (h >>> 0).toString(10);
        _hashCache[s] = res;
        trimCache(_hashCache, 256);
        return res;
    }

    function getWallpaperThumb(path: string, buster: var): string {
        let clean = String(path || "").split(/[?#]/)[0];
        if (clean.indexOf("file://") === 0)
            clean = clean.substring(7);
        const b = buster !== undefined ? buster : cacheBuster;
        const cached = Paths.cache + "/videothumbs/" + djb2_hash(clean) + ".jpg";
        if (CUtils.fileExists(cached))
            return cached + (b ? "?v=" + b : "");
        return clean;
    }

    function resolveWallpaperPath(path: string): string {
        let clean = cleanPath(path);
        if (!clean)
            return "";
        if (CUtils.fileExists(clean + "/project.json"))
            clean = clean + "/project.json";
        if (!clean.endsWith("/project.json"))
            return clean;

        if (_thumbCache[clean] !== undefined)
            return _thumbCache[clean];

        let target = "";
        const dir = clean.substring(0, clean.length - 13);
        try {
            const content = CUtils.readFile(clean);
            const json = JSON.parse(content);
            if (json.preview && typeof json.preview === "string") {
                if (!json.preview.includes("..") && !json.preview.startsWith("/")) {
                    const candidate = dir + "/" + json.preview;
                    if (CUtils.fileExists(candidate))
                        target = candidate;
                }
            }
        } catch (e) {
            console.warn("WallpaperBridge: failed to parse project.json:", e);
        }

        if (!target) {
            const candidates = ["preview.png", "preview.jpg", "preview.gif", "preview.webp"];
            for (let i = 0; i < candidates.length; i++) {
                const candidate = dir + "/" + candidates[i];
                if (CUtils.fileExists(candidate)) {
                    target = candidate;
                    break;
                }
            }
        }

        if (target) {
            _thumbCache[clean] = target;
            trimCache(_thumbCache, 256);
            return target;
        }

        return root.fallback;
    }

    function getCategoryFor(w: var): string {
        if (!w)
            return "";
        if (isWorkshopEntry(w.parentDir))
            return "Wallpaper Engine";
        return Wallpapers.categoryFor(w);
    }

    function _weTitleFor(entry: var): string {
        if (!entry || !entry.path)
            return "";
        const p = String(entry.path);
        if (_weTitleCache[p] !== undefined)
            return _weTitleCache[p];
        let title = "";
        try {
            const json = JSON.parse(CUtils.readFile(p));
            if (json.title && typeof json.title === "string")
                title = json.title;
        } catch (e) {}
        if (!title)
            title = (entry.parentDir || "").split("/").pop() || "";
        _weTitleCache[p] = title;
        trimCache(_weTitleCache, 256);
        return title;
    }

    function searchWe(query: string): var {
        const list = root.grouped["Wallpaper Engine"] || [];
        const q = String(query || "").trim().toLowerCase();
        if (!q)
            return list;
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const w = list[i];
            const title = root._weTitleFor(w).toLowerCase();
            const id = ((w.parentDir || "").split("/").pop() || "").toLowerCase();
            if (title.includes(q) || id.includes(q))
                out.push(w);
        }
        return out;
    }

    readonly property var categories: {
        const entries = Wallpapers.model.entries;
        const weList = weWallpapers.entries;
        const baseDir = LibConfig.wallpapersDir;
        const cats = [];
        let hasWe = weList.length > 0;
        for (let i = 0; i < entries.length; i++) {
            const w = entries[i];
            const p = w.parentDir;
            if (isWorkshopEntry(p)) {
                hasWe = true;
                continue;
            }
            if (p !== baseDir) {
                const cat = Wallpapers.categoryFor(w);
                if (cat && !cats.includes(cat))
                    cats.push(cat);
            }
        }
        if (hasWe && !cats.includes("Wallpaper Engine"))
            cats.push("Wallpaper Engine");
        return ["Main"].concat(cats.sort());
    }

    readonly property var grouped: {
        const entries = Wallpapers.model.entries;
        const weList = weWallpapers.entries;
        const baseDir = LibConfig.wallpapersDir;
        const grp = { "Main": [] };
        const weSeen = ({});
        for (let i = 0; i < entries.length; i++) {
            const w = entries[i];
            const p = w.parentDir;
            if (isWorkshopEntry(p)) {
                if (!grp["Wallpaper Engine"])
                    grp["Wallpaper Engine"] = [];
                if (!weSeen[w.path]) {
                    weSeen[w.path] = true;
                    grp["Wallpaper Engine"].push(w);
                }
                continue;
            }
            if (p === baseDir) {
                grp["Main"].push(w);
            } else {
                const cat = Wallpapers.categoryFor(w);
                if (cat) {
                    if (!grp[cat])
                        grp[cat] = [];
                    grp[cat].push(w);
                }
            }
        }
        for (let i = 0; i < weList.length; i++) {
            const w = weList[i];
            if (!grp["Wallpaper Engine"])
                grp["Wallpaper Engine"] = [];
            if (!weSeen[w.path]) {
                weSeen[w.path] = true;
                grp["Wallpaper Engine"].push(w);
            }
        }
        return grp;
    }

    function isCurrent(path: string): bool {
        if (!path)
            return false;
        const clean = cleanPath(path);
        if (!clean)
            return false;
        const activeWe = previewWeDir || committedWeDir;
        if (activeWe) {
            const we = deriveWeDir(clean);
            if (we && we === activeWe)
                return true;
        }
        return clean === cleanPath(Wallpapers.currentCommitted);
    }

    function getPosterPath(path: string): string {
        const clean = cleanPath(path);
        if (!clean)
            return root.fallback;
        const weDir = deriveWeDir(clean);
        if (weDir)
            return Skwd.getPosterPath(weDir) || resolveWallpaperPath(weDir + "/project.json") || root.fallback;
        if (isVideo(clean))
            return getWallpaperThumb(clean);
        return clean;
    }

    function getVisualPath(path: string): string {
        const clean = cleanPath(path);
        if (!clean)
            return "";
        const weDir = deriveWeDir(clean);
        if (weDir) {
            const cached = Skwd.getCachedPosterPath(weDir);
            if (cached)
                return cached;
            return resolveWallpaperPath(weDir + "/project.json");
        }
        return clean;
    }

    function getThumbnailPath(path: string): string {
        const clean = cleanPath(path);
        if (!clean)
            return "";
        const weDir = deriveWeDir(clean);
        if (weDir) {
            const cached = Skwd.getCachedPosterPath(weDir);
            if (cached)
                return cached;
            return resolveWallpaperPath(weDir + "/project.json");
        }
        if (isVideo(clean))
            return getWallpaperThumb(clean);
        return clean;
    }

    function _writeWeDir(weDir: string, targetPath: string): void {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\t%s\n" "$2" "$3" > "$1/$4"', "sh", Paths.state + "/wallpaper", weDir, targetPath, "we_dir.txt"]);
    }

    function syncWeDir(allowDiskWrite: bool): void {
        if (_selfSet || !weDirLoaded || !Wallpapers.currentCommitted)
            return;

        if (Wallpapers.currentCommitted === storedTarget) {
            committedWeDir = storedWeDir;
            return;
        }

        const derived = deriveWeDir(Wallpapers.currentCommitted);
        committedWeDir = derived;
        storedWeDir = derived;
        storedTarget = Wallpapers.currentCommitted;

        if (allowDiskWrite)
            _writeWeDir(derived, Wallpapers.currentCommitted);
    }

    function setWallpaper(path: string, commit = true): void {
        const clean = cleanPath(path);
        if (!clean)
            return;

        selectNonce++;

        const prevWasWe = committedWeDir !== "";
        const prevClean = cleanPath(Wallpapers.currentCommitted);
        const weDir = deriveWeDir(clean);

        if (weDir !== "") {
            if (!prevWasWe && prevClean && !isVideo(prevClean) && !prevClean.toLowerCase().endsWith(".gif") && CUtils.fileExists(prevClean)) {
                lastStaticHoldPath = prevClean;
            } else if (prevWasWe) {
                lastStaticHoldPath = "";
            }

            const posterPath = getPosterPath(weDir + "/project.json");
            if (commit) {
                _lastPreviewPath = "";
                const canFastCommit = !Wallpapers.committed && cleanPath(Wallpapers.current) === cleanPath(posterPath);
                _lastCommitUsedFastPath = canFastCommit;
                _selfSet = true;
                committedWeDir = weDir;
                storedWeDir = weDir;
                storedTarget = posterPath;
                previewWeDir = "";
                _writeWeDir(weDir, posterPath);
                if (canFastCommit)
                    Wallpapers.commit();
                else
                    Wallpapers.setWallpaper(posterPath, true);
                selfSetResetTimer.restart();
            } else {
                previewWeDir = weDir;
                Wallpapers.setWallpaper(posterPath, false);
            }
        } else {
            if (!isVideo(clean) && !clean.toLowerCase().endsWith(".gif"))
                lastStaticHoldPath = clean;
            else
                lastStaticHoldPath = "";

            if (commit) {
                _lastPreviewPath = "";
                const canFastCommit = !Wallpapers.committed && cleanPath(Wallpapers.current) === clean;
                _lastCommitUsedFastPath = canFastCommit;
                _selfSet = true;
                committedWeDir = "";
                storedWeDir = "";
                storedTarget = clean;
                previewWeDir = "";
                _writeWeDir("", clean);
                if (canFastCommit)
                    Wallpapers.commit();
                else
                    Wallpapers.setWallpaper(clean, true);
                selfSetResetTimer.restart();
            } else {
                previewWeDir = "";
                Wallpapers.setWallpaper(clean, false);
            }
        }
    }

    function preview(path: string): void {
        const clean = cleanPath(path);
        if (!clean)
            return;
        if (!Wallpapers.committed && _lastPreviewPath === clean)
            return;
        _lastPreviewPath = clean;
        setWallpaper(path, false);
    }

    function stopPreview(): void {
        _lastPreviewPath = "";
        previewWeDir = "";
        Wallpapers.reset();
        Colours.reset();
    }

    function setRandom(commit = true): void {
        if (commit) {
            _selfSet = true;
            committedWeDir = "";
            storedWeDir = "";
            previewWeDir = "";
            _writeWeDir("", "");
            selfSetResetTimer.restart();
        } else {
            previewWeDir = "";
        }
        Wallpapers.setRandom(commit);
    }

    function refreshAnimatedThumbs(): void {
        cacheBuster = Date.now().toString();
    }

    function setWeVolume(v: real): void {
        Skwd.setVolume(v);
    }
    function setWeSilent(b: bool): void {
        Skwd.setSilent(b);
    }
    function setWeMuteBehindWindows(b: bool): void {
        Skwd.setMuteBehindWindows(b);
    }
    function setWeMuteOnOtherAudio(b: bool): void {
        Skwd.setMuteOnOtherAudio(b);
    }
    function setWeWorkshopDir(v: string): void {
        Skwd.setWorkshopDir(v);
    }

    function syncFromSkwd(): void {
        _syncingSkwd = true;
        weVolume = Skwd.volume;
        weSilent = Skwd.silent;
        weMuteBehindWindows = Skwd.muteBehindWindows;
        weMuteOnOtherAudio = Skwd.muteOnOtherAudio;
        weWorkshopDir = Skwd.workshopDir;
        _syncingSkwd = false;
    }

    onEnableAnimationChanged: {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1/wallpaper" && printf "%s\n" "$2" > "$1/wallpaper/enable_animation.txt"', "sh", Paths.state, enableAnimation ? "1" : "0"]);
    }

    Connections {
        target: Wallpapers

        function onCurrentCommittedChanged(): void {
            if (!root._selfSet && root.weDirLoaded) {
                if (root.committedWeDir !== "" && Wallpapers.currentCommitted !== root.storedTarget) {
                    root.committedWeDir = "";
                    root.storedWeDir = "";
                    root.storedTarget = Wallpapers.currentCommitted;
                    root._writeWeDir("", Wallpapers.currentCommitted);
                } else {
                    root.syncWeDir(true);
                }
            }
        }
    }

    Connections {
        target: Skwd

        function onVolumeChanged(): void { root.syncFromSkwd(); }
        function onSilentChanged(): void { root.syncFromSkwd(); }
        function onMuteBehindWindowsChanged(): void { root.syncFromSkwd(); }
        function onMuteOnOtherAudioChanged(): void { root.syncFromSkwd(); }
        function onWorkshopDirChanged(): void { root.syncFromSkwd(); }
    }

    Timer {
        id: selfSetResetTimer

        interval: 600
        onTriggered: root._selfSet = false
    }

    FileView {
        path: `${Paths.state}/wallpaper/enable_animation.txt`
        printErrors: false
        onLoaded: {
            const val = text().trim();
            if (val === "0")
                root.enableAnimation = false;
            else if (val === "1")
                root.enableAnimation = true;
        }
    }

    FileView {
        path: `${Paths.state}/wallpaper/we_dir.txt`
        printErrors: false
        onLoaded: {
            const raw = text().replace(/\r?\n$/, "");
            const parts = raw.split("\t");
            root.storedWeDir = parts[0] || "";
            root.storedTarget = parts[1] || "";
            root.weDirLoaded = true;
            root.syncWeDir(false);
            if (root.committedWeDir === "") {
                const cleanWall = root.cleanPath(Wallpapers.currentCommitted);
                if (cleanWall && !root.isVideo(cleanWall) && !cleanWall.toLowerCase().endsWith(".gif"))
                    root.lastStaticHoldPath = cleanWall;
            }
        }
        onLoadFailed: {
            root.weDirLoaded = true;
            root.syncWeDir(false);
            if (root.committedWeDir === "") {
                const cleanWall = root.cleanPath(Wallpapers.currentCommitted);
                if (cleanWall && !root.isVideo(cleanWall) && !cleanWall.toLowerCase().endsWith(".gif"))
                    root.lastStaticHoldPath = cleanWall;
            }
        }
    }

    Component.onCompleted: {
        CUtils.mkdirp(Paths.state + "/wallpaper");
        syncFromSkwd();
    }
}
