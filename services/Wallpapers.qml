pragma Singleton

import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.Models
import qs.services
import qs.utils

Searcher {
    id: root

    readonly property string currentNamePath: `${Paths.state}/wallpaper/path.txt`
    readonly property list<string> smartArg: GlobalConfig.services.smartScheme ? [] : ["--no-smart"]
    readonly property string fallback: Quickshell.shellPath("assets/wallpapers/Material-Wave.png")

    property bool showPreview: false
    property bool enableAnimation: true
    readonly property string current: (showPreview && previewWeDir === "") ? previewPath : actualCurrent
    property string previewPath
    property string actualCurrent
    property bool previewColourLock
    property bool pendingPreviewClear

    readonly property list<string> validVideoExtensions: ["mp4", "webm", "mkv", "avi", "mov", "wmv", "flv"]
    property string wallpaperMode: "static"
    property string cacheBuster: ""
    property string rollbackPath: ""
    property string rollbackMode: ""
    property bool isTrackingRollback: false
    
    // Track and restore the last used wallpaper per mode using low-overhead execution
    property string lastStatic: ""
    property string lastAnimated: ""

    property string committedWeDir: ""
    property string previewWeDir: ""
    property string storedWeDir: ""
    property string storedTarget: ""
    property bool weDirLoaded: false
    property bool pathLoaded: false
    property bool _selfSet: false
    property int selectNonce: 0
    property var _thumbCache: ({})
    property string lastStaticHoldPath: ""

    function cleanPath(raw: string): string {
        if (!raw) return "";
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
        let clean = cleanPath(path);
        if (!clean) return "";
        if (clean.endsWith("/project.json")) {
            return clean.substring(0, clean.length - 13);
        }
        if (CUtils.fileExists(clean + "/project.json")) {
            return clean;
        }
        let dir = clean.substring(0, clean.lastIndexOf('/'));
        if (dir && CUtils.fileExists(dir + "/project.json")) {
            return dir;
        }
        let parentDir = dir ? dir.substring(0, dir.lastIndexOf('/')) : "";
        if (parentDir && CUtils.fileExists(parentDir + "/project.json")) {
            try {
                let json = JSON.parse(CUtils.readFile(parentDir + "/project.json"));
                if (json.preview && typeof json.preview === "string") {
                    let expected = parentDir + "/" + json.preview;
                    if (expected === clean) {
                        return parentDir;
                    }
                }
            } catch (e) {}
        }
        return "";
    }

    function isCurrent(path: string): bool {
        if (!path) return false;
        let clean = cleanPath(path);
        if (!clean) return false;
        let currentClean = cleanPath(actualCurrent);
        if (clean === currentClean) return true;
        let currentWe = committedWeDir || deriveWeDir(currentClean);
        if (currentWe) {
            let we = deriveWeDir(clean);
            if (we && we === currentWe) return true;
        }
        return false;
    }

    function syncWeDir(allowDiskWrite: bool): void {
        if (_selfSet || !pathLoaded || !weDirLoaded || !actualCurrent) return;

        if (actualCurrent === storedTarget) {
            committedWeDir = storedWeDir;
            return;
        }

        let derived = deriveWeDir(actualCurrent);
        committedWeDir = derived;
        storedWeDir = derived;
        storedTarget = actualCurrent;

        if (allowDiskWrite) {
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\t%s\n" "$2" "$3" > "$1/$4"', "sh", Paths.state + "/wallpaper", derived, actualCurrent, "we_dir.txt"]);
        }
    }

    function resolveWallpaperPath(path: string): string {
        let clean = cleanPath(path);
        if (!clean) return "";
        if (CUtils.fileExists(clean + "/project.json")) {
            clean = clean + "/project.json";
        }
        if (!clean.endsWith("/project.json")) {
            return clean;
        }

        if (_thumbCache[clean] !== undefined) {
            return _thumbCache[clean];
        }

        let target = "";
        let dir = clean.substring(0, clean.length - 13);
        try {
            let content = CUtils.readFile(clean);
            let json = JSON.parse(content);
            if (json.preview && typeof json.preview === "string") {
                if (!json.preview.includes("..") && !json.preview.startsWith("/")) {
                    let candidate = dir + "/" + json.preview;
                    if (CUtils.fileExists(candidate)) {
                        target = candidate;
                    }
                }
            }
        } catch (e) {
            console.warn("Failed to parse project.json:", e);
        }

        if (!target) {
            const candidates = ["preview.png", "preview.jpg", "preview.gif", "preview.webp"];
            for (let i = 0; i < candidates.length; i++) {
                let candidate = dir + "/" + candidates[i];
                if (CUtils.fileExists(candidate)) {
                    target = candidate;
                    break;
                }
            }
        }

        if (target) {
            _thumbCache[clean] = target;
            return target;
        }

        return root.fallback;
    }

    property var _hashCache: ({})

    Process {
        id: setWallpaperCliProc

        property string lastTarget: ""

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 && lastTarget && root.isVideo(lastTarget)) {
                Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s" "$2" > "$1/path.txt"', "sh", Paths.state + "/wallpaper", lastTarget]);
            }
        }
    }

    Timer {
        id: setWallpaperCliTimer
        interval: 250
        repeat: false
        property string pendingTarget: ""
        onTriggered: {
            if (pendingTarget) {
                setWallpaperCliProc.lastTarget = pendingTarget;
                setWallpaperCliProc.command = ["caelestia", "wallpaper", "-f", pendingTarget, ...root.smartArg];
                setWallpaperCliProc.running = true;
            }
        }
    }

    Timer {
        id: colorReleaseTimer
        interval: 180 
        repeat: false
        onTriggered: {
            // Safety check: only clear the preview if no new lock has been engaged
            if (!previewColourLock && pendingPreviewClear) {
                Colours.showPreview = false;
                pendingPreviewClear = false;
            }
        }
    }

    function djb2_hash(s) {
        if (!s) return "0";
        if (_hashCache[s] !== undefined) return _hashCache[s];

        let h = 5381;
        for (let i = 0; i < s.length; i++) {
            h = ((h << 5) + h) + s.charCodeAt(i);
            h |= 0;
        }
        const res = (h >>> 0).toString(10);
        _hashCache[s] = res;
        return res;
    }

    function getWallpaperThumb(path, buster) {
        let clean = String(path || "").split(/[?#]/)[0];
        if (clean.indexOf("file://") === 0) clean = clean.substring(7);
        let b = buster !== undefined ? buster : cacheBuster;
        return Paths.cache + "/videothumbs/" + djb2_hash(clean) + ".jpg" + (b ? "?v=" + b : "");
    }

    function isVideo(path: string): bool {
        if (!path) return false;
        const clean = String(path).split(/[?#]/)[0].toLowerCase();
        const index = clean.lastIndexOf(".");
        const ext = index >= 0 ? clean.slice(index + 1) : "";
        return validVideoExtensions.includes(ext);
    }

    function isWorkshopEntry(parentDir: string): bool {
        if (!parentDir) return false;
        if (parentDir.includes("steamapps/workshop/content/431960")) return true;
        const customDir = Skwd.workshopDir || Skwd.resolvedWorkshopDir;
        return customDir !== "" && (parentDir === customDir || parentDir.startsWith(customDir + "/"));
    }

    readonly property var categories: {
        let dummy = root.list;
        const baseDir = Paths.wallsdir;
        let cats = [];
        for (let i = 0; i < root.list.length; i++) {
            let p = root.list[i].parentDir;
            if (isWorkshopEntry(p)) {
                let cat = "Wallpaper Engine";
                if (!cats.includes(cat)) cats.push(cat);
                continue;
            }
            if (p !== baseDir) {
                let cat = p.slice(baseDir.length + 1);
                if (cat.includes("/")) cat = cat.slice(0, cat.indexOf("/"));
                if (!cats.includes(cat)) cats.push(cat);
            }
        }
        return ["Main"].concat(cats.sort());
    }

    readonly property var grouped: {
        let dummy = root.list;
        const baseDir = Paths.wallsdir;
        let grp = { "Main": [] };
        for (let i = 0; i < root.list.length; i++) {
            let w = root.list[i];
            let p = w.parentDir;
            if (isWorkshopEntry(p)) {
                let cat = "Wallpaper Engine";
                if (!grp[cat]) grp[cat] = [];
                grp[cat].push(w);
                continue;
            }
            if (p === baseDir) {
                grp["Main"].push(w);
            } else {
                let cat = p.slice(baseDir.length + 1);
                if (cat.includes("/")) cat = cat.slice(0, cat.indexOf("/"));
                if (!grp[cat]) grp[cat] = [];
                grp[cat].push(w);
            }
        }
        return grp;
    }

    function getCategoryFor(w: FileSystemEntry): string {
        if (isWorkshopEntry(w.parentDir)) {
            return "Wallpaper Engine";
        }
        let category = w.parentDir.slice(Paths.wallsdir.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function setWallpaperMode(mode) {
        wallpaperMode = mode;
    }

    function captureRollbackState() {
        if (!isTrackingRollback) {
            rollbackPath = actualCurrent;
            rollbackMode = wallpaperMode;
            isTrackingRollback = true;
        }
    }

    onWallpaperModeChanged: {
        if (_selfSet)
            return;
        captureRollbackState();
        
        const target = wallpaperMode === "animated" ? lastAnimated : lastStatic;

        if (target !== "") {
            if (!isVideo(target) && !target.toLowerCase().endsWith(".gif") && !deriveWeDir(target)) {
                lastStaticHoldPath = cleanPath(target);
            } else {
                lastStaticHoldPath = "";
            }
            actualCurrent = target;
            if (showPreview) {
                previewPath = target;
                if (String(Colours.scheme).startsWith("dynamic")) {
                    if (!getPreviewColoursProc.running) {
                        getPreviewColoursProc.startFor(target);
                    }
                }
            } else {
                Quickshell.execDetached(["caelestia", "wallpaper", "-f", target, ...smartArg]);
            }
        }
    }

    onEnableAnimationChanged: {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1/wallpaper" && printf "%s\n" "$2" > "$1/wallpaper/enable_animation.txt"', "sh", Paths.state, enableAnimation ? "1" : "0"]);
    }

    function setRandom(): void {
        Quickshell.execDetached(["caelestia", "wallpaper", "-r", ...smartArg]);
    }

    function setWallpaper(path: string): void {
        let clean = cleanPath(path);
        if (!clean) return;

        let prevWasWe = root.committedWeDir !== "";
        let prevClean = cleanPath(root.actualCurrent);
        let wePath = deriveWeDir(clean);
        let targetPath = resolveWallpaperPath(clean);

        if (wePath === "") {
            if (!isVideo(targetPath) && !targetPath.toLowerCase().endsWith(".gif")) {
                lastStaticHoldPath = cleanPath(targetPath);
            } else {
                lastStaticHoldPath = "";
            }
        } else {
            if (!prevWasWe && prevClean && !isVideo(prevClean) && !prevClean.toLowerCase().endsWith(".gif") && CUtils.fileExists(prevClean)) {
                lastStaticHoldPath = prevClean;
            } else if (prevWasWe) {
                lastStaticHoldPath = "";
            }
        }

        _selfSet = true;
        committedWeDir = wePath;
        storedWeDir = wePath;
        storedTarget = targetPath;
        actualCurrent = targetPath;
        _selfSet = false;

        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\t%s\n" "$2" "$3" > "$1/$4"', "sh", Paths.state + "/wallpaper", wePath, targetPath, "we_dir.txt"]);

        isTrackingRollback = false;
        previewColourLock = true;
        pendingPreviewClear = false;

        _selfSet = true;
        if (isVideo(targetPath)) {
            lastAnimated = targetPath;
            wallpaperMode = "animated";
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\n" "$2" > "$1/$3"', "sh", Paths.state + "/wallpaper", targetPath, "last_animated.txt"]);
        } else {
            lastStatic = targetPath;
            wallpaperMode = "static";
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\n" "$2" > "$1/$3"', "sh", Paths.state + "/wallpaper", targetPath, "last_static.txt"]);
        }
        _selfSet = false;

        stopPreview();

        setWallpaperCliTimer.pendingTarget = targetPath;
        setWallpaperCliTimer.restart();

        selectNonce++;
    }

    function preview(path: string): void {
        captureRollbackState();

        let clean = cleanPath(path);
        if (!clean) return;

        let weDir = deriveWeDir(clean);
        previewWeDir = weDir;

        let targetPath = resolveWallpaperPath(clean);

        if (previewPath === targetPath && showPreview) return;

        previewPath = targetPath;
        showPreview = true;

        if (String(Colours.scheme).startsWith("dynamic")) {
            if (!getPreviewColoursProc.running) {
                getPreviewColoursProc.startFor(targetPath);
            }
        }
    }

    function stopPreview(): void {
        showPreview = false;
        previewWeDir = "";
        
        if (getPreviewColoursProc.running) {
            getPreviewColoursProc.running = false;
        }

        if (isTrackingRollback) {
            _selfSet = true;
            wallpaperMode = rollbackMode;
            actualCurrent = rollbackPath;
            _selfSet = false;
            isTrackingRollback = false;
            
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", rollbackPath, ...smartArg]);
        }

        if (previewColourLock) {
            pendingPreviewClear = true;
        } else {
            Colours.showPreview = false;
            pendingPreviewClear = false;
        }
    }

    function getPosterPath(path: string): string {
        let clean = cleanPath(path);
        if (!clean) return root.fallback;
        let weDir = deriveWeDir(clean);
        if (weDir) {
            return Skwd.getPosterPath(weDir) || root.fallback;
        }
        if (isVideo(clean)) {
            return getWallpaperThumb(clean);
        }
        return clean;
    }

    function getVisualPath(path: string): string {
        let clean = cleanPath(path);
        if (!clean) return "";
        let weDir = deriveWeDir(clean);
        if (weDir) {
            let cached = Skwd.getCachedPosterPath(weDir);
            if (cached) return cached;
            return resolveWallpaperPath(clean);
        }
        return clean;
    }

    function getThumbnailPath(path: string): string {
        let clean = cleanPath(path);
        if (!clean) return "";
        let weDir = deriveWeDir(clean);
        if (weDir) {
            let cached = Skwd.getCachedPosterPath(weDir);
            if (cached) return cached;
            return resolveWallpaperPath(clean);
        }
        if (isVideo(clean)) {
            return getWallpaperThumb(clean);
        }
        return clean;
    }

    onPreviewColourLockChanged: {
        if (!previewColourLock && pendingPreviewClear) {
            colorReleaseTimer.restart();
        }
    }

    list: wallpapers.entries
    key: "relativePath"
    useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    IpcHandler {
        function get(): string {
            return root.actualCurrent;
        }

        function set(path: string): void {
            root.setWallpaper(path);
        }

        function list(): string {
            return root.list.map(w => w.path).join("\n");
        }

        function preview(path: string): void {
            root.preview(path);
        }

        function stopPreview(): void {
            root.stopPreview();
        }

        function setMode(mode: string): void {
            root.setWallpaperMode(mode);
        }

        target: "wallpaper"
    }

    FileView {
        path: `${Paths.state}/wallpaper/enable_animation.txt`
        printErrors: false
        onLoaded: {
            const val = text().trim();
            if (val === "0") root.enableAnimation = false;
            else if (val === "1") root.enableAnimation = true;
        }
    }

    FileView {
        path: `${Paths.state}/wallpaper/we_dir.txt`
        printErrors: false
        onLoaded: {
            let raw = text().replace(/\r?\n$/, "");
            let parts = raw.split("\t");
            root.storedWeDir = parts[0] || "";
            root.storedTarget = parts[1] || "";
            root.weDirLoaded = true;
            if (root.pathLoaded) {
                root.syncWeDir(false);
                if (root.committedWeDir === "") {
                    const cleanWall = root.cleanPath(root.actualCurrent);
                    if (cleanWall && !root.isVideo(cleanWall) && !cleanWall.toLowerCase().endsWith(".gif"))
                        root.lastStaticHoldPath = cleanWall;
                }
            }
        }
        onLoadFailed: {
            root.weDirLoaded = true;
            if (root.pathLoaded) {
                root.syncWeDir(false);
                if (root.committedWeDir === "") {
                    const cleanWall = root.cleanPath(root.actualCurrent);
                    if (cleanWall && !root.isVideo(cleanWall) && !cleanWall.toLowerCase().endsWith(".gif"))
                        root.lastStaticHoldPath = cleanWall;
                }
            }
        }
    }

    onActualCurrentChanged: {
        if (!root._selfSet && root.weDirLoaded && root.pathLoaded) {
            root.syncWeDir(true);
        }
    }

    FileView {
        path: root.currentNamePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let wall = text().trim();
            if (!wall) {
                wall = root.fallback;
                Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
            }
            let wasPathLoaded = root.pathLoaded;
            let isExternal = (root.pathLoaded && root.storedTarget !== wall);
            let prevWasWe = root.committedWeDir !== "";
            let prevClean = root.cleanPath(root.actualCurrent);
            root._selfSet = true;
            root.actualCurrent = wall;
            if (root.isVideo(root.actualCurrent)) {
                wallpaperMode = "animated";
                if (!root.lastAnimated) root.lastAnimated = wall;
            } else {
                wallpaperMode = "static";
                if (!root.lastStatic) root.lastStatic = wall;
            }
            root._selfSet = false;
            root.pathLoaded = true;
            root.previewColourLock = false;

            if (root.weDirLoaded) {
                root.syncWeDir(isExternal);
                if (root.committedWeDir === "") {
                    const cleanWall = root.cleanPath(wall);
                    if (!root.isVideo(cleanWall) && !cleanWall.toLowerCase().endsWith(".gif")) {
                        root.lastStaticHoldPath = cleanWall;
                    } else {
                        root.lastStaticHoldPath = "";
                    }
                } else if (!wasPathLoaded) {
                    root.lastStaticHoldPath = "";
                } else if (isExternal && !prevWasWe && prevClean && !root.isVideo(prevClean) && !prevClean.toLowerCase().endsWith(".gif") && CUtils.fileExists(prevClean)) {
                    root.lastStaticHoldPath = prevClean;
                } else if (prevWasWe) {
                    root.lastStaticHoldPath = "";
                }
            }
        }
        onLoadFailed: {
            root._selfSet = true;
            root.actualCurrent = root.fallback;
            root._selfSet = false;
            root.pathLoaded = true;
            root.previewColourLock = false;
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
            if (root.weDirLoaded) {
                root.syncWeDir(false);
            }
            if (root.committedWeDir === "") {
                root.lastStaticHoldPath = root.fallback;
            }
        }
    }

    FileView {
        path: `${Paths.state}/wallpaper/last_static.txt`
        printErrors: false
        onLoaded: {
            const val = text().trim();
            if (val) root.lastStatic = val;
        }
    }

    FileView {
        path: `${Paths.state}/wallpaper/last_animated.txt`
        printErrors: false
        onLoaded: {
            const val = text().trim();
            if (val) root.lastAnimated = val;
        }
    }

    function updateCombinedList() {
        let arr = [];
        for (let i = 0; i < wallpapers.entries.length; i++) {
            arr.push(wallpapers.entries[i]);
        }
        for (let i = 0; i < weWallpapers.entries.length; i++) {
            arr.push(weWallpapers.entries[i]);
        }
        root.list = arr;
    }

    property bool _syncingSkwd: false
    property real weVolume: 0.15
    property bool weSilent: false
    property bool weMuteBehindWindows: false
    property bool weMuteOnOtherAudio: false
    property string weWorkshopDir: ""

    onWeVolumeChanged: {
        if (!_syncingSkwd) Skwd.setVolume(weVolume);
    }
    onWeSilentChanged: {
        if (!_syncingSkwd) Skwd.setSilent(weSilent);
    }
    onWeMuteBehindWindowsChanged: {
        if (!_syncingSkwd) Skwd.setMuteBehindWindows(weMuteBehindWindows);
    }
    onWeMuteOnOtherAudioChanged: {
        if (!_syncingSkwd) Skwd.setMuteOnOtherAudio(weMuteOnOtherAudio);
    }
    onWeWorkshopDirChanged: {
        if (!_syncingSkwd) Skwd.setWorkshopDir(weWorkshopDir);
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

    Connections {
        target: Skwd
        function onVolumeChanged(): void { root.syncFromSkwd(); }
        function onSilentChanged(): void { root.syncFromSkwd(); }
        function onMuteBehindWindowsChanged(): void { root.syncFromSkwd(); }
        function onMuteOnOtherAudioChanged(): void { root.syncFromSkwd(); }
        function onWorkshopDirChanged(): void { root.syncFromSkwd(); }
    }

    Component.onCompleted: {
        CUtils.mkdirp(Paths.state + "/wallpaper");
        syncFromSkwd();
    }

    FileSystemModel {
        id: wallpapers
        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Files
        nameFilters: Array.from(Images.validImageExtensions).concat(Array.from(Images.validVideoExtensions)).map(e => `*.${e}`).concat(["project.json"])
        onEntriesChanged: root.updateCombinedList()
    }

    FileSystemModel {
        id: weWallpapers
        recursive: true
        path: Skwd.workshopDir || Skwd.resolvedWorkshopDir || (Paths.home + "/.local/share/Steam/steamapps/workshop/content/431960")
        filter: FileSystemModel.Files
        nameFilters: ["project.json"]
        onEntriesChanged: root.updateCombinedList()
    }

    Process {
        id: getPreviewColoursProc

        property string currentProcessingPath: ""

        command: ["caelestia", "wallpaper", "-p", currentProcessingPath, ...root.smartArg]

        function startFor(path) {
            if (!path) return;
            currentProcessingPath = path;
            running = true;
        }

        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.showPreview) return;

                const raw = text ? text.trim() : "";
                if (raw) {
                    try {
                        JSON.parse(raw);
                        Colours.load(raw, true);
                        Colours.showPreview = true;
                    } catch (e) {
                        // Ignore incomplete or invalid output
                    }
                }

                if (root.showPreview && root.previewPath !== "" && root.previewPath !== getPreviewColoursProc.currentProcessingPath) {
                    getPreviewColoursProc.startFor(root.previewPath);
                }
            }
        }
    }

    property bool _refreshing: false
    property bool restoreWallpaperMode: false
    property var itemBusters: ({})

    FileView {
        path: "/tmp/caelestia_thumb_ready.txt"
        watchChanges: true
        printErrors: false
        onLoaded: {
            const raw = text().trim();
            if (!raw) return;
            
            const lines = raw.split("\n");
            let busters = Object.assign({}, root.itemBusters);
            let changed = false;
            const now = Date.now().toString();

            for (let i = 0; i < lines.length; i++) {
                let line = lines[i].trim();
                if (line.indexOf("file://") === 0) line = line.substring(7);
                if (line && !busters[line]) {
                    busters[line] = now;
                    busters["file://" + line] = now;
                    changed = true;
                }
            }
            if (changed) {
                root.itemBusters = busters;
            }
        }
    }

    function refreshAnimatedThumbs() {
        if (_refreshing) return;
        itemBusters = {};
        _refreshing = true;
        _extractThumbsProc.running = true;
    }

    Process {
        id: _extractThumbsProc

        command: ["caelestia", "wallpaper", "--extract-thumbs"]
        onExited: (exitCode, exitStatus) => {
            root._refreshing = false;
            root.cacheBuster = Date.now().toString();
            root.restoreWallpaperMode = true;
        }
    }

    Component.onDestruction: {
        if (setWallpaperCliTimer.running && setWallpaperCliTimer.pendingTarget) {
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", setWallpaperCliTimer.pendingTarget, ...root.smartArg]);
        }
    }
}
