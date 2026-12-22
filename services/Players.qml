pragma Singleton

import QtQml
import Quickshell
import Quickshell.Services.Mpris
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components.misc

Singleton {
    id: root

    readonly property list<MprisPlayer> list: Mpris.players.values
    readonly property MprisPlayer active: props.manualActive ?? list.find(p => getIdentity(p) === GlobalConfig.services.defaultPlayer) ?? list.find(p => p.isPlaying) ?? list[0] ?? null
    property alias manualActive: props.manualActive

    signal trackChanged(title: string, artist: string)
    property MprisPlayer rememberedPlayer: null
    readonly property MprisPlayer recentPlayer: list.find(p => p.isPlaying) ?? root.rememberedPlayer ?? root.active

    onListChanged: {
        if (root.rememberedPlayer && !list.includes(root.rememberedPlayer))
            root.rememberedPlayer = null;
    }

    // Apps that expose in-app volume control over MPRIS. Sources not in this list
    // fall back to per-stream PipeWire volume control. Add new entries here.
    readonly property list<string> appVolumePlayers: [ "Spotify", "Fastpotify" ]

    // Dedup key for progressive metadata (e.g. mpv-mpris/yt-dlp player fills title then artist later).
    property string lastNowPlayingKey: ""

    function getIdentity(player: MprisPlayer): string {
        if (!player)
            return "";
        const alias = GlobalConfig.services.playerAliases.values.find(a => a.from === player.identity);
        return alias?.to ?? player.identity;
    }

    function supportsAppVolume(player: MprisPlayer): bool {
        if (!player)
            return false;
        const identity = root.getIdentity(player).toLowerCase();
        return root.appVolumePlayers.some(id => identity.includes(id.toLowerCase()));
    }

    function getVideoId(player: MprisPlayer): string {
        if (!player)
            return "";
        const url = String(player.metadata["xesam:url"] ?? "");
        const fromUrl = url.match(/(?:[?&]v=|youtu\.be\/|youtube\.com\/(?:shorts|live)\/)([\w-]{11})/)?.[1];
        if (fromUrl)
            return fromUrl;
        return String(player.trackArtUrl ?? "").match(/img\.youtube\.com\/vi\/([\w-]{11})/)?.[1] ?? "";
    }

    function getArtUrl(player: MprisPlayer): string {
        if (!player)
            return "";
        if (player.trackArtUrl)
            return player.trackArtUrl;

        const url = player.metadata["xesam:url"] ?? "";
        if (url.startsWith("https://www.youtube.com/watch")) {
            // Fallback for youtube
            const id = url.match(/[?&]v=([\w-]{11})/)?.[1];
            return id ? `https://img.youtube.com/vi/${id}/hqdefault.jpg` : "";
        }
        return "";
    }

    // The lyric backend is fed from here, not from the desktop-lyric overlay or the
    // Media dashboard: those components are conditionally created/hidden, which made
    // lyric fetching depend on opening the dashboard or on a restart.
    // Keep duration out of the key: live MPRIS streams (Firefox/YouTube) republish an
    // oscillating mpris:length indefinitely, which would restart the sync timer and
    // retrigger lyric loads forever. Length changes update the duration separately.
    readonly property string lyricsTrackKey: {
        const p = root.active;
        if (!p)
            return "";
        return [String(p.trackArtist ?? ""), String(p.trackTitle ?? ""), String(p.trackAlbum ?? ""), root.getVideoId(p)].join("\u0000");
    }

    function syncLyricsTrack(): void {
        const p = root.active;
        if (!p || (String(p.trackTitle ?? "").trim() === "" && String(p.trackArtist ?? "").trim() === "")) {
            Lyrics.clearTrack();
            return;
        }
        Lyrics.setTrack(String(p.trackArtist ?? ""), String(p.trackTitle ?? ""), String(p.trackAlbum ?? ""), Number(p.length ?? 0), root.getVideoId(p));
    }

    function syncLyricsLength(): void {
        const p = root.active;
        if (!p)
            return;
        if (String(p.trackTitle ?? "").trim() === "" && String(p.trackArtist ?? "").trim() === "")
            return;
        Lyrics.setTrack(String(p.trackArtist ?? ""), String(p.trackTitle ?? ""), String(p.trackAlbum ?? ""), Number(p.length ?? 0), root.getVideoId(p));
    }

    onLyricsTrackKeyChanged: lyricsSyncTimer.restart()
    Component.onCompleted: root.syncLyricsTrack()

    // Firefox/YouTube publishes metadata in stages (title, then artist, then length),
    // so an undebounced sync restarted the lyric load several times per track and made
    // the dashboard loading state flash. Settle first.
    Timer {
        id: lyricsSyncTimer
        interval: 350
        onTriggered: root.syncLyricsTrack()
    }

    // Quickshell only emits postTrackChanged when trackid/url/title change, so late
    // artist updates (common with mpv-mpris + yt-dlp player) never retrigger it. Watch
    // title/artist too and toast once both are usable.
    function maybeToastNowPlaying(): void {
        const player = root.active;
        if (!player)
            return;

        const title = player.trackTitle ?? "";
        const artist = player.trackArtist ?? "";
        if (!title || !artist)
            return;

        const key = `${getIdentity(player)}\0${player.uniqueId}\0${title}\0${artist}`;
        if (key === lastNowPlayingKey)
            return;

        lastNowPlayingKey = key;
        root.trackChanged(title, artist);

        if (!GlobalConfig.utilities.toasts.nowPlaying)
            return;

        Toaster.toast(Tr.tr("Now playing"), Tr.trCtx("%1 - %2", "track artist and title").arg(artist).arg(title), "music_note");
    }

    // Also debounce the "now playing" edge: a metadata tick mid-load must not make the
    // notch grab the top slot (which hides the dyn-lyrics pill for a second) repeatedly.
    Timer {
        id: nowPlayingTimer
        interval: 300
        onTriggered: root.maybeToastNowPlaying()
    }

    onActiveChanged: lastNowPlayingKey = ""

    Connections {
        function onPostTrackChanged(): void {
            nowPlayingTimer.restart();
        }

        function onTrackTitleChanged(): void {
            nowPlayingTimer.restart();
        }

        function onTrackArtistChanged(): void {
            nowPlayingTimer.restart();
        }

        function onLengthChanged(): void {
            root.syncLyricsLength();
        }

        function onIsPlayingChanged(): void {
            if (root.active?.isPlaying)
                root.rememberedPlayer = root.active;
        }

        target: root.active
    }

    PersistentProperties {
        id: props

        property MprisPlayer manualActive

        reloadableId: "players"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaToggle"
        description: "Toggle media playback"
        onPressed: {
            const active = root.active;
            if (active && active.canTogglePlaying)
                active.togglePlaying();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaPrev"
        description: "Previous track"
        onPressed: {
            const active = root.active;
            if (active && active.canGoPrevious)
                active.previous();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaNext"
        description: "Next track"
        onPressed: {
            const active = root.active;
            if (active && active.canGoNext)
                active.next();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaStop"
        description: "Stop media playback"
        onPressed: root.active?.stop()
    }

    InternalIpc.Handler {
        function getActive(prop: string): string {
            const active = root.active;
            return active ? active[prop] ?? "Invalid property" : "No active player";
        }

        function list(): string {
            return root.list.map(p => root.getIdentity(p)).join("\n");
        }

        function play(): void {
            const active = root.active;
            if (active?.canPlay)
                active.play();
        }

        function pause(): void {
            const active = root.active;
            if (active?.canPause)
                active.pause();
        }

        function playPause(): void {
            const active = root.active;
            if (active?.canTogglePlaying)
                active.togglePlaying();
        }

        function previous(): void {
            const active = root.active;
            if (active?.canGoPrevious)
                active.previous();
        }

        function next(): void {
            const active = root.active;
            if (active?.canGoNext)
                active.next();
        }

        function stop(): void {
            root.active?.stop();
        }

        target: "mpris"
    }
}
