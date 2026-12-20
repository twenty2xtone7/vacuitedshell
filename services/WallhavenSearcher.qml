pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.utils
import qs.services

Singleton {
    id: root

    readonly property string apiBase: "https://wallhaven.cc/api/v1"
    readonly property string apiKey: prefsAdapter.apiKey || (GlobalConfig.services.wallhavenApiKey ?? "")

    // Search & pagination state
    property bool loading: false
    property bool loadingMore: false
    property bool hasLoadedOnce: false
    property string lastError: ""
    property string lastQuery: ""
    property int currentPage: 1
    property int lastPage: 1
    property int totalResults: 0
    property string lastSeed: ""
    property string activeSorting: "toplist"
    property var results: []
    property var currentWallpaper: null
    property string downloadingId: ""
    property int downloadNonce: 0
    property int _requestSeq: 0

    // Filters
    property var filters: ({
        "categories": "111",
        "purity": "100",
        "sorting": "toplist",
        "order": "desc",
        "topRange": "1M",
        "atleast": "",
        "resolutions": "",
        "ratios": "",
        "colors": ""
    })

    signal searchComplete(var results, var meta)
    signal resultsAppended(var newResults, var meta)
    signal searchFailed(string error)
    signal downloadProgress(string id, real progress)
    signal downloadComplete(string id, string path)
    signal downloadFailed(string id, string error)

    function buildUrl(path: string, params: var): string {
        let url = apiBase + path + "?";
        const paramList = [];

        for (const key in params) {
            if (params[key] !== undefined && params[key] !== null && params[key] !== "") {
                paramList.push(`${key}=${encodeURIComponent(params[key])}`);
            }
        }

        if (apiKey) {
            paramList.push(`apikey=${encodeURIComponent(apiKey)}`);
        }

        return url + paramList.join("&");
    }

    function _fetch(query: string, page: int, sortingOverride: string, append: bool): void {
        const q = String(query ?? "").trim();
        let sort = sortingOverride || filters.sorting || "toplist";
        if (q === "" && sort === "relevance")
            sort = "toplist";

        root._requestSeq += 1;
        const seq = root._requestSeq;

        root.loading = true;
        root.loadingMore = append;
        root.lastError = "";
        root.lastQuery = q;
        root.activeSorting = sort;

        if (!append) {
            root.currentPage = page;
            root.lastSeed = "";
        }

        let purity = String(filters.purity || "100");
        if (!root.apiKey && purity.length >= 3 && purity[2] === "1")
            purity = purity.slice(0, 2) + "0";
        if (purity === "000")
            purity = "100";

        const params = {
            "categories": filters.categories || "111",
            "purity": purity,
            "sorting": sort,
            "page": String(page)
        };

        if (q !== "")
            params.q = q;
        if (sort !== "random")
            params.order = filters.order || "desc";
        if (sort === "toplist")
            params.topRange = filters.topRange || "1M";
        if (sort === "random" && append && root.lastSeed !== "")
            params.seed = root.lastSeed;
        if (filters.atleast)
            params.atleast = filters.atleast;
        if (filters.resolutions)
            params.resolutions = filters.resolutions;
        if (filters.ratios)
            params.ratios = filters.ratios;
        if (filters.colors)
            params.colors = filters.colors;

        const url = buildUrl("/search", params);
        console.log("Wallhaven fetch:", url.replace(/apikey=[^&]+/, "apikey=<REDACTED>"));

        Requests.get(url, (text, metadata) => {
            if (seq !== root._requestSeq)
                return;

            try {
                const json = JSON.parse(text);
                if (json.error) {
                    root.loading = false;
                    root.loadingMore = false;
                    root.lastError = String(json.error);
                    root.searchFailed(root.lastError);
                    return;
                }

                const data = Array.isArray(json.data) ? json.data : [];

                if (append) {
                    const seen = {};
                    for (let i = 0; i < root.results.length; i++) {
                        const existing = root.results[i];
                        if (existing && existing.id)
                            seen[existing.id] = true;
                    }
                    const uniqueNew = [];
                    for (let i = 0; i < data.length; i++) {
                        const item = data[i];
                        if (item && item.id && !seen[item.id]) {
                            seen[item.id] = true;
                            uniqueNew.push(item);
                        }
                    }
                    root.results = root.results.concat(uniqueNew);

                    if (json.meta) {
                        root.currentPage = json.meta.current_page || page;
                        root.lastPage = json.meta.last_page || 1;
                        root.totalResults = json.meta.total ?? root.results.length;
                        if (json.meta.seed)
                            root.lastSeed = json.meta.seed;
                    } else {
                        root.currentPage = page;
                    }

                    root.hasLoadedOnce = true;
                    root.loading = false;
                    root.loadingMore = false;
                    root.lastError = "";
                    root.resultsAppended(uniqueNew, json.meta || {});
                    root.searchComplete(data, json.meta || {});
                } else {
                    root.results = data;

                    if (json.meta) {
                        root.currentPage = json.meta.current_page || page;
                        root.lastPage = json.meta.last_page || 1;
                        root.totalResults = json.meta.total ?? data.length;
                        root.lastSeed = json.meta.seed || "";
                    } else {
                        root.currentPage = page;
                        root.lastPage = 1;
                        root.totalResults = data.length;
                        root.lastSeed = "";
                    }

                    root.hasLoadedOnce = true;
                    root.loading = false;
                    root.loadingMore = false;
                    root.lastError = "";
                    root.searchComplete(data, json.meta || {});
                }
            } catch (e) {
                root.loading = false;
                root.loadingMore = false;
                root.lastError = qsTr("Invalid response from Wallhaven");
                console.error("Wallhaven parse error:", e);
                root.searchFailed(root.lastError);
            }
        }, (errorString, metadata) => {
            if (seq !== root._requestSeq)
                return;

            const code = metadata?.statusCode ?? 0;
            let msg = errorString || qsTr("Failed to connect to Wallhaven");
            if (code === 401)
                msg = qsTr("Unauthorized — check your Wallhaven API key");
            else if (code === 429)
                msg = qsTr("Rate limited by Wallhaven (45 req/min). Wait a moment and retry.");
            else if (code >= 500)
                msg = qsTr("Wallhaven server error (HTTP %1). Try again shortly.").arg(code);

            root.loading = false;
            root.loadingMore = false;
            root.lastError = msg;
            console.warn("Wallhaven request error:", code, msg);
            root.searchFailed(msg);
        });
    }

    function browse(): void {
        _fetch(lastQuery, 1, "", false);
    }

    function search(query: string, page: int): void {
        const p = (!page || page < 1) ? 1 : page;
        _fetch(query ?? "", p, "", false);
    }

    function searchRandom(query: string): void {
        setFilter("sorting", "random");
        _fetch(query ?? "", 1, "random", false);
    }

    function searchNextPage(): void {
        if (!loading && currentPage < lastPage)
            _fetch(lastQuery, currentPage + 1, activeSorting, true);
    }

    function setApiKey(key: string): void {
        const trimmed = String(key ?? "").trim();
        prefsAdapter.apiKey = trimmed;
        CUtils.mkdirp(Paths.config);
        prefsStore.writeAdapter();

        if (!trimmed) {
            const p = String(filters.purity || "100");
            if (p.length >= 3 && p[2] === "1") {
                const nextP = p.slice(0, 2) + "0";
                setFilter("purity", nextP === "000" ? "100" : nextP);
            }
        }
    }

    function setFilter(key: string, value: string): void {
        const newFilters = {
            "categories": filters.categories,
            "purity": filters.purity,
            "sorting": filters.sorting,
            "order": filters.order,
            "topRange": filters.topRange,
            "atleast": filters.atleast,
            "resolutions": filters.resolutions,
            "ratios": filters.ratios,
            "colors": filters.colors
        };
        newFilters[key] = value;
        filters = newFilters;
    }

    function toggleCategory(index: int): void {
        if (index < 0 || index > 2)
            return;
        const cur = String(filters.categories || "111").padEnd(3, "1");
        const chars = cur.split("");
        chars[index] = chars[index] === "1" ? "0" : "1";
        const next = chars.join("");
        if (next === "000")
            return;
        setFilter("categories", next);
    }

    function setPurity(sfw: bool, sketchy: bool, nsfw: bool): void {
        if (!apiKey && nsfw)
            console.warn("Wallhaven: NSFW requires an API key");
        let p = (sfw ? "1" : "0") + (sketchy ? "1" : "0") + (nsfw && apiKey ? "1" : "0");
        if (p === "000")
            p = "100";
        setFilter("purity", p);
    }

    function setResolution(width: int, height: int): void {
        if (width > 0 && height > 0)
            setFilter("atleast", `${width}x${height}`);
        else
            setFilter("atleast", "");
    }

    function setSorting(sorting: string): void {
        setFilter("sorting", sorting);
    }

    function resetFilters(): void {
        filters = ({
            "categories": "111",
            "purity": "100",
            "sorting": "toplist",
            "order": "desc",
            "topRange": "1M",
            "atleast": "",
            "resolutions": "",
            "ratios": "",
            "colors": ""
        });
    }

    function extFor(wallpaper: var): string {
        if (!wallpaper)
            return "jpg";
        const ft = String(wallpaper.file_type || "").toLowerCase();
        if (ft === "image/png")
            return "png";
        if (ft === "image/jpeg" || ft === "image/jpg")
            return "jpg";
        if (ft === "image/webp")
            return "webp";
        const fullPath = String(wallpaper.path || wallpaper.url || "");
        const urlMatch = fullPath.match(/\.([a-zA-Z]{3,4})(?:\?|$)/);
        if (urlMatch) {
            const ext = urlMatch[1].toLowerCase();
            return ext === "jpeg" ? "jpg" : ext;
        }
        return "jpg";
    }

    function localPathFor(wallpaper: var): string {
        if (!wallpaper || !wallpaper.id)
            return "";
        return `${LibConfig.wallpapersDir}/wallhaven-${wallpaper.id}.${extFor(wallpaper)}`;
    }

    function isDownloaded(wallpaper: var): bool {
        const p = localPathFor(wallpaper);
        return p !== "" && CUtils.fileExists(p);
    }

    function _startDownload(wallpaper: var, applyAfter: bool): void {
        if (!wallpaper || !wallpaper.path || !wallpaper.id) {
            console.error("Wallhaven: Invalid wallpaper data");
            downloadFailed("", qsTr("Invalid wallpaper data"));
            return;
        }

        const wallId = String(wallpaper.id);
        const dstPath = localPathFor(wallpaper);

        if (CUtils.fileExists(dstPath)) {
            if (applyAfter) {
                WallpaperBridge.setWallpaper(dstPath);
                Toaster.toast(qsTr("Wallpaper applied"), Paths.shortenHome(dstPath), "wallpaper", Toast.Success);
            } else {
                Toaster.toast(qsTr("Already saved"), Paths.shortenHome(dstPath), "check_circle", Toast.Info);
            }
            downloadComplete(wallId, dstPath);
            return;
        }

        if (downloadingId !== "") {
            Toaster.toast(qsTr("Download in progress"), qsTr("Wait for the current download to finish"), "downloading", Toast.Info);
            return;
        }

        const ext = extFor(wallpaper);
        const tmpPath = `${Paths.cache}/wallhaven-${wallId}.tmp`;

        currentWallpaper = {
            "id": wallId,
            "ext": ext
        };
        downloadProc.wallpaperId = wallId;
        downloadProc.dstPath = dstPath;
        downloadProc.applyAfter = applyAfter;
        downloadProc.command = [
            "sh",
            "-c",
            'mkdir -p "$(dirname "$1")" "$(dirname "$2")" && if curl -fLsS --connect-timeout 15 --max-time 120 -o "$1" "$3" && test -s "$1"; then mv -f "$1" "$2"; else rm -f "$1"; exit 1; fi',
            "sh",
            tmpPath,
            dstPath,
            String(wallpaper.path)
        ];

        root.downloadingId = wallId;
        console.log("Wallhaven: Downloading", wallpaper.path, "to", dstPath);
        downloadProc.running = true;
    }

    function downloadWallpaper(wallpaper: var): void {
        _startDownload(wallpaper, true);
    }

    function saveWallpaper(wallpaper: var): void {
        _startDownload(wallpaper, false);
    }

    FileView {
        id: prefsStore

        path: `${Paths.config}/wallhaven.json`
        preload: true
        printErrors: false
        watchChanges: false

        JsonAdapter {
            id: prefsAdapter

            property string apiKey: ""
        }
    }

    IpcHandler {
        function doSearch(query: string): void {
            search(query, 1);
        }

        function doRandom(query: string): void {
            searchRandom(query);
        }

        target: "wallhaven"
    }

    Process {
        id: downloadProc

        property string wallpaperId: ""
        property string dstPath: ""
        property bool applyAfter: true

        // qmllint disable signal-handler-parameters
        onExited: code => {
            const id = wallpaperId;
            const dst = dstPath;
            const shouldApply = applyAfter;
            root.downloadingId = "";
            root.currentWallpaper = null;

            if (code === 0 && CUtils.fileExists(dst)) {
                root.downloadNonce += 1;
                if (shouldApply) {
                    WallpaperBridge.setWallpaper(dst);
                    Toaster.toast(qsTr("Wallpaper applied"), Paths.shortenHome(dst), "wallpaper", Toast.Success);
                } else {
                    Toaster.toast(qsTr("Wallpaper saved"), Paths.shortenHome(dst), "download_done", Toast.Success);
                }
                root.downloadComplete(id, dst);
            } else {
                const err = qsTr("Download failed (HTTP/network error, code %1)").arg(code);
                console.error("Wallhaven:", err);
                Toaster.toast(qsTr("Wallhaven download failed"), err, "error", Toast.Error);
                root.downloadFailed(id, err);
            }
        }
    }
}
