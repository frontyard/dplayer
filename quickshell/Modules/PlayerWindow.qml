pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import DuxVideo
import qs.Common
import qs.DCommon.FileBrowser
import qs.DCommon.Widgets
import qs.DCommon.Common as DC
import qs.Services

FloatingWindow {
    id: window

    readonly property var log: Log.scoped("PlayerWindow")

    readonly property var toplevel: {
        const list = ToplevelManager.toplevels?.values ?? [];
        for (const t of list) {
            if (t.appId === "dev.duxlabs.video")
                return t;
        }
        return null;
    }
    readonly property real videoAspect: {
        const params = player.videoParams;
        if (params && params.aspect !== undefined && params.aspect !== 0)
            return params.aspect;
        if (params && params.w > 0 && params.h > 0)
            return params.w / params.h;
        return 0;
    }
    readonly property string videoSizeKey: {
        if (!player.hasVideo)
            return "";
        const params = player.videoParams;
        if (!params || !(params.w > 0) || !(params.h > 0) || !(params.aspect > 0))
            return "";
        return params.w + "x" + params.h + "@" + videoAspect;
    }
    property string osdText: ""
    property bool infoOpen: false
    property bool playlistOpen: false
    property var settingsWindow: null

    title: player.mediaTitle !== "" ? player.mediaTitle : I18n.tr("Dux Video", "application name")
    implicitWidth: 960
    implicitHeight: 540
    minimumSize: Qt.size(480, 270)
    color: "black"
    surfaceFormat.opaque: false

    // One close path for the header button and compositor-driven closes
    // (super+q et al.): there is no tray and no hidden playback, so closing
    // always tears the whole app down — daemon included, via child reaping.
    function performClose() {
        Qt.quit();
    }

    onClosed: performClose()

    Component.onCompleted: {
        if (!SettingsData.controlsAutoHide)
            controlsLayer.reveal();
        if (SettingsData.rememberVolume && SettingsData.lastVolume >= 0)
            player.setVolume(SettingsData.lastVolume, false);
        if (DuxVideoService.connected)
            reportNow(true);
    }

    // Entering fullscreen briefly reveals the floating strips before autohide.
    onFullscreenChanged: {
        if (window.fullscreen)
            controlsLayer.reveal();
        reportNow();
    }
    onVisibleChanged: reportNow()
    onInfoOpenChanged: reportNow()
    onAspectModeIndexChanged: reportNow()

    FloatingWindowControls {
        id: windowControls
        targetWindow: window
    }

    // For a player, the header's expand glyph means fullscreen, not window
    // maximize — remap tryToggleMaximize accordingly.
    QtObject {
        id: headerControls
        readonly property bool canMinimize: windowControls.canMinimize
        readonly property bool canMaximize: windowControls.canMaximize
        readonly property var targetWindow: window
        function tryStartMove() { windowControls.tryStartMove(); }
        function tryMinimize() { windowControls.tryMinimize(); }
        function tryToggleMaximize() { window.toggleFullscreen(); }
    }

    FileBrowserModal {
        id: openDialog
        multiple: true
        bucket: "player"
        browserTitle: I18n.tr("Open Media", "file picker window title")
        fileExtensions: [
            "*.mp4", "*.mkv", "*.webm", "*.avi", "*.mpg", "*.mpeg", "*.ts", "*.m2ts",
            "*.m4v", "*.mov", "*.wmv", "*.flv", "*.3gp", "*.3g2", "*.vob", "*.ogv",
            "*.divx", "*.asf", "*.rm", "*.rmvb", "*.m2v", "*.f4v",
            "*.mp3", "*.m4a", "*.flac", "*.ogg", "*.opus", "*.wav", "*.aac", "*.wma",
            "*.ape", "*.aiff", "*.aif", "*.wv", "*.mpc", "*.oga", "*.ac3", "*.dts", "*.eac3"
        ]
        onAccepted: paths => {
            if (paths.length > 0)
                openUrls(paths.map(p => FilePaths.toFileUrl(p)));
        }
    }

    function showOsd(text) {
        osdText = text;
        osdTimer.restart();
    }

    function configuredMotionMs(durationMs) {
        if (Theme.reduceMotion)
            return 0;
        return Math.max(0, Math.round(durationMs));
    }

    function fmtTime(seconds) {
        if (!isFinite(seconds) || seconds < 0)
            seconds = 0;
        const h = Math.floor(seconds / 3600);
        const m = Math.floor((seconds % 3600) / 60);
        const s = Math.floor(seconds % 60);
        const mm = (m < 10 && h > 0 ? "0" : "") + m;
        const ss = (s < 10 ? "0" : "") + s;
        return h > 0 ? `${h}:${mm}:${ss}` : `${m}:${ss}`;
    }

    // ---- playback -------------------------------------------------------------
    // libmpv does the decoding/rendering through MpvItem (in the stage below);
    // the `player` QtObject is a facade presenting the rest of the UI with a
    // stable second-based, 0-100-volume API, so panels and the daemon state
    // report do not care what the engine looks like.

    QtObject {
        id: player

        readonly property bool ready: mpv.ready
        readonly property real position: mpv.position
        readonly property real duration: mpv.duration
        readonly property bool paused: mpv.paused
        readonly property real volume: mpv.volume
        readonly property bool muted: mpv.muted
        readonly property real speed: mpv.speed
        readonly property string path: mpv.path
        readonly property bool idleActive: mpv.idleActive
        readonly property bool eofReached: mpv.eofReached
        readonly property bool seeking: mpv.seeking
        readonly property bool pausedForCache: mpv.pausedForCache
        readonly property int cacheBufferingState: mpv.cacheBufferingState
        readonly property bool hasVideo: mpv.hasVideo
        readonly property string loopFile: mpv.loopFile
        readonly property string loopPlaylist: mpv.loopPlaylist
        readonly property bool shuffle: mpv.shuffle
        readonly property int playlistCount: mpv.playlistCount
        readonly property int playlistPos: mpv.playlistPos
        readonly property var playlist: mpv.playlist
        readonly property string hwdecCurrent: mpv.hwdecCurrent
        readonly property int audioId: mpv.audioId
        // subtitleId is facade state, not mpv's sid: it is the menu ordinal
        // across all subtitle tracks. Each track entry carries the extraction
        // index for its own media or external subtitle source. mpv never
        // selects or renders subtitles — the overlay below does.
        property int subtitleId: -1
        property var subCues: []
        property int subCuesTrack: -1
        property string subCuesPath: ""
        readonly property string subText: {
            if (!subVisibility || subCues.length === 0)
                return "";
            const pos = position;
            let lo = 0, hi = subCues.length - 1, idx = -1;
            while (lo <= hi) {
                const mid = (lo + hi) >> 1;
                if (subCues[mid].start <= pos) {
                    idx = mid;
                    lo = mid + 1;
                } else {
                    hi = mid - 1;
                }
            }
            if (idx < 0)
                return "";
            const cue = subCues[idx];
            return pos < cue.end ? cue.text : "";
        }
        readonly property bool subVisibility: subtitleId >= 0
        readonly property var videoParams: mpv.videoParams
        readonly property var metadata: mpv.metadata
        readonly property string mediaTitle: mpv.mediaTitle
        property var trackList: []
        property var audioTrackEntries: []
        property int audioTrackCount: 0
        property var subtitleTrackEntries: []
        property int subtitleTrackCount: 0
        property int _lastSubTrack: -1
        property bool _autoSubtitlePending: false

        // Observed properties reach QML later, so feedback reads mpv directly or uses the requested target.
        function mpvNumber(name, fallback) {
            const value = mpv.getMpvProperty(name);
            return typeof value === "number" && isFinite(value) ? value : fallback;
        }

        function mpvText(name) {
            const value = mpv.getMpvProperty(name);
            return value === undefined || value === null ? "" : value.toString();
        }

        function feedbackEnabled(feedback) {
            return feedback !== false;
        }

        function playbackActive() {
            const idle = mpv.getMpvProperty("idle-active");
            return typeof idle === "boolean" ? !idle : !idleActive;
        }

        function showPositionOsd(pos, total) {
            if (typeof pos !== "number" || !isFinite(pos))
                pos = mpvNumber("time-pos", position);
            if (typeof total !== "number" || !isFinite(total))
                total = mpvNumber("duration", duration);
            window.showOsd(window.fmtTime(pos) + " / " + window.fmtTime(total));
        }

        function clampedSeekTarget(value, total) {
            if (!isFinite(value) || value < 0)
                return 0;
            if (isFinite(total) && total > 0 && value > total)
                return total;
            return value;
        }

        function frameStepTarget(direction) {
            const total = mpvNumber("duration", duration);
            let fps = mpvNumber("estimated-vf-fps", 0);
            if (fps <= 0)
                fps = mpvNumber("container-fps", 0);
            const frameDuration = fps > 0 ? 1 / fps : 0;
            return clampedSeekTarget(mpvNumber("time-pos", position) + direction * frameDuration, total);
        }

        function showVolumeOsd(level) {
            if (typeof level !== "number" || !isFinite(level))
                level = mpvNumber("volume", volume);
            window.showOsd(I18n.tr("Volume %1%", "osd volume level").arg(Math.round(level)));
        }

        function showPauseOsd(paused) {
            window.showOsd(paused ? I18n.tr("Pause", "osd playback state") : I18n.tr("Play", "osd playback state"));
        }

        function showSubtitleOsd(id) {
            if (id < 0) {
                window.showOsd(I18n.tr("Subtitles off", "osd subtitles disabled"));
                return;
            }
            const title = trackTitle("sub", id);
            if (title !== "")
                window.showOsd(I18n.tr("Subtitles: %1", "osd selected subtitle track").arg(title));
        }

        function decodeFileComponent(component) {
            try {
                return decodeURIComponent(component);
            } catch (e) {
                return component;
            }
        }

        function playlistEntryTitle(index) {
            if (index < 0 || index >= playlist.length)
                return "";
            const entry = playlist[index];
            if (!entry)
                return "";
            const filename = entry.filename || "";
            if (filename !== "") {
                let base = filename.split("/").pop();
                if (filename.indexOf("://") !== -1) {
                    base = base.split("?")[0].split("#")[0];
                    base = decodeFileComponent(base);
                }
                if (base !== "")
                    return base;
            }
            return entry.title || "";
        }

        function showPlaylistEntryOsd(index) {
            const title = playlistEntryTitle(index);
            if (title !== "")
                window.showOsd(title);
        }

        // mpv track entries carry title and lang (ISO 639 code) natively.
        function trackLabel(track, type, ordinal) {
            const title = track.title || "";
            const lang = track.lang || "";
            if (title !== "" && lang !== "")
                return I18n.tr("%1 (%2)", "track label with title then language code").arg(title).arg(lang);
            if (title !== "")
                return title;

            let fallback;
            switch (type) {
            case "audio":
                fallback = I18n.tr("Audio %1", "numbered audio track label").arg(ordinal + 1);
                break;
            case "sub":
                fallback = I18n.tr("Subtitle %1", "numbered subtitle track label").arg(ordinal + 1);
                break;
            default:
                fallback = I18n.tr("Video %1", "numbered video track label").arg(ordinal + 1);
                break;
            }
            if (lang !== "")
                return I18n.tr("%1 — %2", "track language then numbered track label").arg(lang).arg(fallback);
            return fallback;
        }

        function trackTitle(type, id) {
            for (const entry of trackList) {
                if (entry.type === type && entry.id === id)
                    return entry.title;
            }
            return "";
        }

        function refreshTracks() {
            if (subCuesPath !== "" && subCuesPath !== mpv.path) {
                subCues = [];
                subCuesTrack = -1;
            }
            const list = [];
            let audioOrdinal = 0;
            let subOrdinal = 0;
            let embeddedSubOrdinal = 0;
            let videoOrdinal = 0;
            const externalSubOrdinals = {};
            for (const track of mpv.trackList) {
                if (track.type === "video") {
                    list.push({ "type": "video", "id": track.id, "selected": track.selected === true,
                                "title": trackLabel(track, "video", videoOrdinal) });
                    videoOrdinal++;
                } else if (track.type === "audio") {
                    list.push({ "type": "audio", "id": track.id, "selected": mpv.audioId === track.id,
                                "title": trackLabel(track, "audio", audioOrdinal) });
                    audioOrdinal++;
                } else if (track.type === "sub") {
                    const external = track.external === true;
                    const externalPath = external ? track["external-filename"] || "" : "";
                    let extractionIndex;
                    if (external) {
                        extractionIndex = externalSubOrdinals[externalPath] ?? 0;
                        externalSubOrdinals[externalPath] = extractionIndex + 1;
                    } else {
                        extractionIndex = embeddedSubOrdinal;
                        embeddedSubOrdinal++;
                    }
                    list.push({ "type": "sub", "id": subOrdinal, "mpvId": track.id,
                                "selected": subtitleId === subOrdinal,
                                "title": trackLabel(track, "sub", subOrdinal),
                                "external": external, "externalPath": externalPath,
                                "extractionIndex": extractionIndex });
                    subOrdinal++;
                }
            }
            trackList = list;
            audioTrackEntries = list.filter(entry => entry.type === "audio");
            audioTrackCount = audioOrdinal;
            subtitleTrackEntries = [{ "type": "sub", "id": -1, "selected": subtitleId < 0,
                                        "title": I18n.tr("Off", "subtitle track off entry") }]
                                   .concat(list.filter(entry => entry.type === "sub"));
            subtitleTrackCount = subOrdinal;
            autoSelectSubtitle();
        }

        function resetSubtitles() {
            subtitleId = -1;
            _lastSubTrack = -1;
            subCues = [];
            subCuesTrack = -1;
            subCuesPath = "";
            _autoSubtitlePending = false;
        }

        function prepareSubtitlesForNewFile() {
            resetSubtitles();
            _autoSubtitlePending = true;
            refreshTracks();
        }

        function applySubtitle(id) {
            subtitleId = id;
            refreshTracks();
            updateSubCues();
        }

        function chooseSubtitle(id, feedback) {
            if (id < -1 || id >= subtitleTrackCount)
                return;
            _autoSubtitlePending = false;
            applySubtitle(id);
            if (feedbackEnabled(feedback))
                showSubtitleOsd(id);
        }

        function autoSelectSubtitle() {
            if (!_autoSubtitlePending || subtitleTrackCount < 1)
                return;
            _autoSubtitlePending = false;
            if (SettingsData.autoShowSubtitles)
                applySubtitle(0);
        }

        function open(url) {
            resetSubtitles();
            mpv.open(url);
        }

        function togglePause(feedback) {
            mpv.togglePause();
            const paused = mpv.getMpvProperty("pause") === true;
            if (feedbackEnabled(feedback))
                showPauseOsd(paused);
            return paused;
        }

        function stop(feedback) {
            mpv.stop();
            if (feedbackEnabled(feedback))
                window.showOsd(I18n.tr("Stopped", "osd playback stopped"));
        }

        function seekRelative(seconds, feedback) {
            const total = mpvNumber("duration", duration);
            const target = clampedSeekTarget(mpvNumber("time-pos", position) + seconds, total);
            mpv.seekRelative(seconds);
            if (feedbackEnabled(feedback) && playbackActive())
                showPositionOsd(target, total);
        }

        function seekAbsolute(seconds, feedback) {
            const total = mpvNumber("duration", duration);
            const target = clampedSeekTarget(seconds < 0 ? total + seconds : seconds, total);
            mpv.seekAbsolute(seconds);
            if (feedbackEnabled(feedback) && playbackActive())
                showPositionOsd(target, total);
        }

        function seekPercent(percent, feedback) {
            const total = mpvNumber("duration", duration);
            const target = clampedSeekTarget(total * percent / 100, total);
            mpv.seekPercent(percent);
            if (feedbackEnabled(feedback) && playbackActive())
                showPositionOsd(target, total);
        }

        function currentVolume() {
            return mpvNumber("volume", volume);
        }

        function setVolume(volume, feedback) {
            const clamped = Math.max(0, Math.min(100, volume));
            mpv.setVolume(clamped);
            if (feedbackEnabled(feedback))
                showVolumeOsd(clamped);
        }

        function setMuted(muted, feedback) {
            mpv.setMuted(muted);
            const actual = mpv.getMpvProperty("mute") === true;
            if (feedbackEnabled(feedback)) {
                if (actual)
                    window.showOsd(I18n.tr("Muted", "osd muted state"));
                else
                    showVolumeOsd();
            }
            return actual;
        }

        function toggleMuted(feedback) {
            const muted = mpv.getMpvProperty("mute") === true;
            return setMuted(!muted, feedback);
        }

        function setPaused(paused, feedback) {
            mpv.setPaused(paused);
            const actual = mpv.getMpvProperty("pause") === true;
            if (feedbackEnabled(feedback))
                showPauseOsd(actual);
            return actual;
        }

        function currentSpeed() {
            return mpvNumber("speed", speed);
        }

        function setSpeed(speed, feedback) {
            mpv.setSpeed(speed);
            if (!feedbackEnabled(feedback))
                return;
            const actual = mpvNumber("speed", speed);
            window.showOsd(I18n.tr("Speed %1×", "osd playback speed").arg(actual.toFixed(2)));
        }

        function setLoop(mode, feedback) {
            const normalized = mode === "file" || mode === "playlist" ? mode : "no";
            mpv.setLoop(normalized);
            if (!feedbackEnabled(feedback))
                return;
            switch (normalized) {
            case "file":
                window.showOsd(I18n.tr("Loop file", "osd loop enabled"));
                break;
            case "playlist":
                window.showOsd(I18n.tr("Loop playlist", "osd playlist loop enabled"));
                break;
            default:
                window.showOsd(I18n.tr("Loop off", "osd loop disabled"));
                break;
            }
        }

        function toggleLoopFile(feedback) {
            const looping = mpvText("loop-file") === "inf";
            setLoop(looping ? "no" : "file", feedback);
        }

        function cycleAudio(feedback) {
            const entries = audioTrackEntries;
            if (entries.length < 1)
                return;
            const currentId = mpvNumber("aid", audioId);
            let current = 0;
            for (let i = 0; i < entries.length; i++) {
                if (entries[i].id === currentId) {
                    current = i;
                    break;
                }
            }
            const next = entries[(current + 1) % entries.length].id;
            setAudioId(next, feedback);
        }

        function fileSystemPath(path) {
            if (!path)
                return "";
            return path.startsWith("/") ? path : FilePaths.fromUrl(path);
        }

        // Subtitles are rendered by the app's overlay, not mpv: mpv is
        // configured with sid=no, so it neither decodes nor composites them.
        // Cues come from the daemon's ffmpeg extraction and land in subCues.
        // Embedded tracks are extracted from the media; external tracks from
        // their own subtitle file, each by stream order inside that source.
        function updateSubCues() {
            if (subtitleId < 0) {
                subCues = [];
                subCuesTrack = -1;
                subCuesPath = "";
                return;
            }
            let subTrack = null;
            for (const entry of trackList) {
                if (entry.type === "sub" && entry.id === subtitleId) {
                    subTrack = entry;
                    break;
                }
            }
            if (!subTrack)
                return;
            const path = mpv.path;
            const fsPath = fileSystemPath(path);
            const externalPath = subTrack.external ? fileSystemPath(subTrack.externalPath) : "";
            if (subTrack.external && externalPath === "") {
                window.showOsd(I18n.tr("Subtitles unavailable", "osd subtitle extraction failed"));
                return;
            }
            const wantTrack = subtitleId;
            DuxVideoService.call("subs.cues", {
                "path": fsPath,
                "track": subTrack.extractionIndex,
                "externalPath": externalPath
            }, data => {
                if (subtitleId !== wantTrack || mpv.path !== path)
                    return;
                if (!data || data.error || !data.cues) {
                    window.showOsd(I18n.tr("Subtitles unavailable", "osd subtitle extraction failed"));
                    return;
                }
                subCues = data.cues;
                subCuesTrack = wantTrack;
                subCuesPath = path;
            });
        }

        // mpv-style rotation: track 1, track 2, ..., off, track 1
        function cycleSubtitle() {
            const n = subtitleTrackCount;
            if (n < 1)
                return;
            let next = subtitleId + 1;
            if (next >= n)
                next = -1;
            chooseSubtitle(next);
        }

        function cycleSubVisibility() {
            let next;
            if (subtitleId >= 0) {
                _lastSubTrack = subtitleId;
                next = -1;
            } else {
                next = _lastSubTrack >= 0 ? _lastSubTrack : 0;
            }
            chooseSubtitle(next);
        }

        function setAudioId(id, feedback) {
            mpv.setAudioId(id);
            if (!feedbackEnabled(feedback))
                return;
            const actual = mpvNumber("aid", id);
            const title = trackTitle("audio", actual);
            if (title !== "")
                window.showOsd(I18n.tr("Audio: %1", "osd selected audio track").arg(title));
        }

        function setSubtitleId(id, feedback) {
            chooseSubtitle(id, feedback);
        }

        // mpv writes the screenshot itself; there is no completion feedback
        // through the command interface, so the OSD is advisory.
        function screenshot() {
            mpv.screenshot();
            window.showOsd(I18n.tr("Screenshot saved to %1", "osd screenshot result, %1 is the destination folder").arg(Quickshell.env("HOME") + "/Pictures"));
        }

        function getMpvProperty(name) {
            return mpv.getMpvProperty(name);
        }

        function openAppend(url) {
            mpv.openAppend(url);
        }

        function playlistNext(feedback) {
            const before = mpvNumber("playlist-pos", playlistPos);
            mpv.playlistNext();
            const after = mpvNumber("playlist-pos", before);
            if (feedbackEnabled(feedback) && after !== before)
                showPlaylistEntryOsd(after);
        }

        function playlistPrev(feedback) {
            const before = mpvNumber("playlist-pos", playlistPos);
            mpv.playlistPrev();
            const after = mpvNumber("playlist-pos", before);
            if (feedbackEnabled(feedback) && after !== before)
                showPlaylistEntryOsd(after);
        }

        function playlistPlayIndex(index, feedback) {
            const before = mpvNumber("playlist-pos", playlistPos);
            mpv.playlistPlayIndex(index);
            const after = mpvNumber("playlist-pos", before);
            if (feedbackEnabled(feedback) && after !== before)
                showPlaylistEntryOsd(after);
        }

        function playlistRemove(index) {
            mpv.playlistRemove(index);
        }

        function playlistClear() {
            mpv.playlistClear();
        }

        function playlistMove(from, to) {
            mpv.playlistMove(from, to);
        }

        function setShuffle(value, feedback) {
            mpv.setShuffle(value);
            if (feedbackEnabled(feedback))
                window.showOsd(value ? I18n.tr("Shuffle on", "osd shuffle enabled") : I18n.tr("Shuffle off", "osd shuffle disabled"));
        }

        function frameStep(feedback) {
            const target = frameStepTarget(1);
            mpv.frameStep();
            if (feedbackEnabled(feedback) && hasVideo)
                showPositionOsd(target, mpvNumber("duration", duration));
        }

        function frameBackStep(feedback) {
            const target = frameStepTarget(-1);
            mpv.frameBackStep();
            if (feedbackEnabled(feedback) && hasVideo)
                showPositionOsd(target, mpvNumber("duration", duration));
        }

        function resizeWindow(w, h) {
            mpv.resizeWindow(w, h);
        }
    }

    Connections {
        target: I18n
        function onTranslationsLoadedChanged() { player.refreshTracks(); }
        function onCommonTranslationsLoadedChanged() { player.refreshTracks(); }
    }

    // ---- daemon commands -----------------------------------------------------

    function handleCommand(data) {
        switch (data.action) {
        case "open":
            openUrls(data.urls || [], data.append === true);
            break;
        case "next":
            player.playlistNext();
            break;
        case "prev":
            player.playlistPrev();
            break;
        case "playlistPlayIndex":
            if (data.index !== undefined)
                player.playlistPlayIndex(data.index);
            break;
        case "playlistRemove":
            if (data.index !== undefined)
                player.playlistRemove(data.index);
            break;
        case "playlistClear":
            player.playlistClear();
            break;
        case "playlistMove":
            if (data.from !== undefined && data.to !== undefined)
                player.playlistMove(data.from, data.to);
            break;
        case "shuffle":
            player.setShuffle(data.value === true);
            break;
        case "play":
            player.setPaused(false);
            break;
        case "pause":
            player.setPaused(true);
            break;
        case "toggle":
            player.togglePause();
            break;
        case "stop":
            player.stop();
            break;
        case "seek":
            player.seekRelative(data.offset || 0);
            break;
        case "seekTo":
        case "setPosition":
            player.seekAbsolute(data.position || 0);
            break;
        case "seekPercent":
            player.seekPercent(Math.max(0, Math.min(100, data.percent ?? 0)));
            break;
        case "volume":
            player.setVolume(Math.max(0, Math.min(100, data.value ?? player.volume)));
            break;
        case "mute":
            player.setMuted(data.value === true);
            break;
        case "speed":
            player.setSpeed(data.value || 1);
            break;
        case "loop":
            player.setLoop(data.mode || "no");
            break;
        case "cycleAudio":
            player.cycleAudio();
            break;
        case "cycleSubtitle":
            player.cycleSubtitle();
            break;
        case "cycleSubVisibility":
            player.cycleSubVisibility();
            break;
        case "setAudioId":
            if (data.id !== undefined)
                player.setAudioId(data.id);
            break;
        case "setSubtitleId":
            if (data.id !== undefined)
                player.setSubtitleId(data.id);
            break;
        case "screenshot":
            player.screenshot();
            break;
        case "frameStep":
            player.frameStep();
            break;
        case "frameBackStep":
            player.frameBackStep();
            break;
        case "command":
            if (Array.isArray(data.args))
                mpv.command(data.args);
            break;
        case "quit":
            Qt.quit();
            break;
        }
    }

    // Queue mode (explicit append, or the openBehavior setting while
    // something is playing): append-play leaves the current file alone and
    // starts the first appended file only when the player is idle.
    // Replace mode: first url replaces the playlist, the rest append after it.
    function openUrls(urls, append) {
        if (urls.length === 0)
            return;
        const queueMode = append || (SettingsData.openBehavior === "append" && !player.idleActive);
        if (queueMode) {
            for (const u of urls)
                player.openAppend(u);
            return;
        }
        player.open(urls[0]);
        for (let i = 1; i < urls.length; i++)
            player.openAppend(urls[i]);
    }

    Connections {
        target: DuxVideoService
        function onPlayerCommand(data) {
            window.handleCommand(data);
        }
        function onConnectedChanged() {
            if (DuxVideoService.connected)
                window.reportNow(true);
        }
    }

    // ---- state reporting -------------------------------------------------------

    function reportNow(includeDetails) {
        const snap = {
            "position": player.position,
            "duration": player.duration,
            "paused": player.paused,
            "idleActive": player.idleActive,
            "eofReached": player.eofReached,
            "volume": player.volume,
            "muted": player.muted,
            "speed": player.speed,
            "mediaTitle": player.mediaTitle,
            "path": player.path,
            "metadata": player.metadata,
            "videoParams": player.videoParams,
            "loopFile": player.loopFile,
            "loopPlaylist": player.loopPlaylist,
            "shuffle": player.shuffle,
            "playlistPos": player.playlistPos,
            "playlistCount": player.playlistCount,
            "playlistPanelOpen": window.playlistOpen,
            "hasVideo": player.hasVideo,
            "seeking": player.seeking,
            "pausedForCache": player.pausedForCache,
            "cacheBufferingState": player.cacheBufferingState,
            "audioId": player.audioId,
            "subtitleId": player.subtitleId,
            "subVisibility": player.subVisibility,
            "windowVisible": window.visible,
            "fullscreen": window.fullscreen,
            "infoPanelOpen": window.infoOpen,
            "aspectMode": aspectModes[aspectModeIndex].value
        };
        if (includeDetails === true) {
            snap.playlist = player.playlist;
            snap.trackList = player.trackList;
        }
        DuxVideoService.report(snap);
    }

    Timer {
        interval: 1000
        running: window.visible
        repeat: true
        onTriggered: window.reportNow()
    }

    Connections {
        target: player
        function onPausedChanged() { window.reportNow(); }
        function onPathChanged() { window.reportNow(); }
        function onIdleActiveChanged() { window.reportNow(); }
        function onSpeedChanged() { window.reportNow(); }
        function onVolumeChanged() {
            SettingsData.lastVolume = player.volume;
            window.reportNow();
        }
        function onMutedChanged() { window.reportNow(); }
        function onPlaylistPosChanged() { window.reportNow(true); }
        function onPlaylistCountChanged() { window.reportNow(true); }
        function onPlaylistChanged() { window.reportNow(true); }
        function onTrackListChanged() { window.reportNow(true); }
        function onVideoParamsChanged() { window.reportNow(); }
        function onPausedForCacheChanged() { window.reportNow(); }
        function onCacheBufferingStateChanged() { window.reportNow(); }
        function onAudioIdChanged() { window.reportNow(); }
        function onSubtitleIdChanged() { window.reportNow(true); }
        function onSubVisibilityChanged() { window.reportNow(); }
        function onLoopFileChanged() { window.reportNow(); }
        function onMediaTitleChanged() { window.reportNow(); }
    }

    // ---- video ------------------------------------------------------------------

    Item {
        id: stage
        anchors.fill: parent
        focus: true
        clip: true

        Rectangle {
            anchors.fill: parent
            color: "black"
        }

        // video-params.aspect follows mpv's aspect override. Stretch is the
        // exception: keepaspect=no scales to the item, so fill the stage.
        MpvItem {
            id: mpv
            anchors.centerIn: parent
            width: {
                if (window.aspectStretch)
                    return stage.width;
                if (window.videoAspect <= 0)
                    return stage.width;
                return Math.min(stage.width, stage.height * window.videoAspect);
            }
            height: {
                if (window.aspectStretch)
                    return stage.height;
                if (window.videoAspect <= 0)
                    return stage.height;
                return Math.min(stage.height, stage.width / window.videoAspect);
            }
        }

        Connections {
            target: mpv
            function onTrackListChanged() { player.refreshTracks(); }
            function onAudioIdChanged() { player.refreshTracks(); }
            function onFileLoaded() { player.prepareSubtitlesForNewFile(); }
        }

        // audio-only placeholder
        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: !player.hasVideo && !player.idleActive

            DIcon {
                name: "music_note"
                size: 72
                color: Theme.surfaceVariantText
                anchors.horizontalCenter: parent.horizontalCenter
            }
            StyledText {
                text: player.mediaTitle
                color: Theme.surfaceText
                font.pixelSize: 18
                anchors.horizontalCenter: parent.horizontalCenter
                horizontalAlignment: Text.AlignHCenter
                width: Math.min(implicitWidth, stage.width - 80)
                elide: Text.ElideMiddle
            }
        }

        // idle placeholder
        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: player.idleActive

            DIcon {
                name: "movie"
                size: 72
                color: Theme.surfaceVariantText
                anchors.horizontalCenter: parent.horizontalCenter
            }
            StyledText {
                text: I18n.tr("Drop a file or open one with dvideo", "empty state")
                color: Theme.surfaceVariantText
                font.pixelSize: 14
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }

        // click surface: reveals controls, toggles fullscreen on double click
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton

            onClicked: controlsLayer.reveal()
            onDoubleClicked: window.toggleFullscreen()
        }

        Keys.onPressed: event => window.handleKey(event)

        // OSD pill, themed after the controls bar. Bottom position lifts
        // above the controls area so it never collides with the bar.
        Rectangle {
            id: osd
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: SettingsData.osdPosition === "top" ? parent.top : undefined
            anchors.bottom: SettingsData.osdPosition === "top" ? undefined : parent.bottom
            anchors.topMargin: header.y + header.height / 2 - height / 2
            anchors.bottomMargin: {
                const baseMargin = 96;
                if (controlsLayer.opacity <= 0)
                    return baseMargin;
                const controlsClearance = controlsBar.anchors.bottomMargin + controlsBar.height + Theme.spacingS;
                return Math.max(baseMargin, controlsClearance);
            }
            width: osdTextItem.implicitWidth + 36
            height: osdTextItem.implicitHeight + 14
            radius: Theme.cornerRadiusL
            color: Theme.overlaySurface
            border.width: 1
            border.color: Theme.outlineMedium
            visible: SettingsData.osdEnabled
            opacity: osdTimer.running ? 1 : 0

            Behavior on anchors.bottomMargin {
                enabled: osd.opacity > 0
                NumberAnimation {
                    duration: window.configuredMotionMs(SettingsData.osdSlideDurationMs)
                }
            }

            StyledText {
                id: osdTextItem
                anchors.centerIn: parent
                text: window.osdText
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeXLarge
            }

            Behavior on opacity {
                NumberAnimation { duration: window.configuredMotionMs(SettingsData.osdFadeDurationMs) }
            }
        }

        Timer {
            id: osdTimer
            interval: Math.max(1, Math.round(SettingsData.osdVisibleDurationMs))
        }

        // Subtitle overlay: app-rendered from daemon-extracted cues; mpv is
        // configured never to render subtitles itself. Themed like the OSD
        // and wraps long lines.
        Rectangle {
            id: subOverlay
            visible: player.subText !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: {
                const baseMargin = SettingsData.subtitleBottomMargin;
                let requiredMargin = baseMargin;
                if (controlsLayer.opacity > 0) {
                    const controlsClearance = controlsBar.anchors.bottomMargin + controlsBar.height + Theme.spacingS;
                    requiredMargin = Math.max(requiredMargin, controlsClearance);
                }
                if (SettingsData.osdPosition === "bottom" && osd.visible && osd.opacity > 0) {
                    const osdClearance = osd.anchors.bottomMargin + osd.height + Theme.spacingS;
                    requiredMargin = Math.max(requiredMargin, osdClearance);
                }
                return requiredMargin;
            }
            width: Math.min(subTextItem.implicitWidth + 32, parent.width * 0.86)
            height: subTextItem.implicitHeight + 16
            radius: Theme.cornerRadiusM
            color: Theme.overlaySurface
            border.width: 1
            border.color: Theme.outlineMedium

            Behavior on anchors.bottomMargin {
                enabled: subOverlay.visible
                NumberAnimation {
                    duration: window.configuredMotionMs(SettingsData.subtitleSlideDurationMs)
                }
            }

            StyledText {
                id: subTextItem
                anchors.centerIn: parent
                width: parent.width - 32
                text: player.subText
                color: Theme.surfaceText
                font.pixelSize: SettingsData.subtitleFontSize
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
        }

    }

    Shortcut {
        sequence: "Escape"
        onActivated: window.escapePressed()
    }

    function toggleFullscreen() {
        window.fullscreen = !window.fullscreen;
    }

    property var aspectModes: [
        { value: "no" },
        { value: "16:9" },
        { value: "4:3" },
        { value: "2.35:1" },
        { value: "stretch" }
    ]
    property int aspectModeIndex: 0
    readonly property bool aspectStretch: aspectModes[aspectModeIndex].value === "stretch"
    readonly property var aspectEntries: aspectModes.map((mode, index) => ({
        value: mode.value,
        title: aspectModeLabel(mode.value),
        selected: index === aspectModeIndex
    }))

    function aspectModeLabel(value) {
        switch (value) {
        case "no":
            return I18n.tr("Original", "aspect ratio mode option");
        case "stretch":
            return I18n.tr("Stretch", "aspect ratio mode option");
        default:
            return value;
        }
    }

    function trimWindowToVideo() {
        if (window.videoAspect <= 0 || window.fullscreen)
            return;
        const maxW = Math.round((window.screen ? window.screen.width : 1920) * 0.6);
        const maxH = Math.round((window.screen ? window.screen.height : 1080) * 0.6);
        const aspect = window.videoAspect;
        // Aim for the video's native size, scaled down into the screen when
        // it does not fit, always keeping the video aspect.
        let w = player.videoParams.w > 0 ? player.videoParams.w : window.width;
        let h = w / aspect;
        if (w > maxW || h > maxH) {
            const scale = Math.min(maxW / w, maxH / h);
            w *= scale;
            h *= scale;
        }
        w = Math.round(w);
        h = Math.round(h);
        window.implicitWidth = w;
        window.implicitHeight = h;
        player.resizeWindow(w, h);
    }

    // Size the window once both the video track and its dimensions are known.
    // Keying off width+height+aspect covers resolution-only changes too, and
    // folding hasVideo into the key retries automatically when mpv reports the
    // dimensions before the selected video track.
    onVideoSizeKeyChanged: {
        if (window.videoSizeKey !== "" && SettingsData.resizeWindowToVideo && !window.aspectStretch)
            window.trimWindowToVideo();
    }

    function fitWindowToVideo() {
        if (!player.hasVideo || window.fullscreen || !SettingsData.resizeWindowToVideo || window.videoAspect <= 0)
            return;
        const w = Math.round(Math.min(stage.width, stage.height * window.videoAspect));
        const h = Math.round(Math.min(stage.height, stage.width / window.videoAspect));
        if (w <= 0 || h <= 0)
            return;
        window.implicitWidth = w;
        window.implicitHeight = h;
        player.resizeWindow(w, h);
    }

    function applyAspectMode() {
        const mode = aspectModes[aspectModeIndex];
        const stretch = mode.value === "stretch";
        mpv.setMpvProperty("video-aspect-override", stretch ? "no" : mode.value);
        mpv.setMpvProperty("keepaspect", !stretch);
        showOsd(I18n.tr("Aspect ratio: %1", "osd selected aspect ratio mode").arg(aspectModeLabel(mode.value)));
    }

    function selectAspectMode(value) {
        for (let i = 0; i < aspectModes.length; i++) {
            if (aspectModes[i].value !== value)
                continue;
            aspectModeIndex = i;
            applyAspectMode();
            return;
        }
    }

    function cycleAspect() {
        const next = (aspectModeIndex + 1) % aspectModes.length;
        selectAspectMode(aspectModes[next].value);
    }

    function escapePressed() {
        if (window.fullscreen)
            window.fullscreen = false;
        else if (infoOpen)
            infoOpen = false;
        else if (playlistOpen)
            playlistOpen = false;
    }

    function handleKey(event) {
        switch (event.key) {
        case Qt.Key_Space:
        case Qt.Key_K:
            player.togglePause();
            break;
        case Qt.Key_Left:
            player.seekRelative(event.modifiers & Qt.ShiftModifier ? -1 : -SettingsData.seekStep);
            break;
        case Qt.Key_Right:
            player.seekRelative(event.modifiers & Qt.ShiftModifier ? 1 : SettingsData.seekStep);
            break;
        case Qt.Key_Down:
            player.seekRelative(-60);
            break;
        case Qt.Key_Up:
            player.seekRelative(60);
            break;
        case Qt.Key_M:
            player.toggleMuted();
            break;
        case Qt.Key_F:
            toggleFullscreen();
            break;
        case Qt.Key_L:
            player.toggleLoopFile();
            break;
        case Qt.Key_O:
            openDialog.open();
            break;
        case Qt.Key_B:
            playlistOpen = !playlistOpen;
            break;
        case Qt.Key_A:
            cycleAspect();
            break;
        case Qt.Key_NumberSign:
            player.cycleAudio();
            break;
        case Qt.Key_Period:
            player.frameStep();
            break;
        case Qt.Key_Comma:
            player.frameBackStep();
            break;
        case Qt.Key_J:
            player.cycleSubtitle();
            break;
        case Qt.Key_V:
            player.cycleSubVisibility();
            break;
        case Qt.Key_BracketLeft:
            player.setSpeed(Math.max(0.25, player.currentSpeed() / 1.1));
            break;
        case Qt.Key_BracketRight:
            player.setSpeed(Math.min(8, player.currentSpeed() * 1.1));
            break;
        case Qt.Key_Q:
            Qt.quit();
            break;
        case Qt.Key_Escape:
            window.escapePressed();
            break;
        default:
            return;
        }
        event.accepted = true;
    }

    WheelHandler {
        onWheel: event => {
            const delta = event.angleDelta.y > 0 ? SettingsData.volumeStep : -SettingsData.volumeStep;
            player.setVolume(Math.max(0, Math.min(100, player.currentVolume() + delta)));
        }
    }

    // ---- overlays ------------------------------------------------------------------
    // Header and footer float over the video on semi-transparent cards in every
    // mode, revealed on mouse movement and autohidden after a timeout.

    Item {
        id: controlsLayer
        anchors.fill: parent
        opacity: 0
        visible: opacity > 0

        Keys.onPressed: event => window.handleKey(event)

        property double lastActivity: 0

        function reveal() {
            lastActivity = Date.now();
            opacity = 1;
        }

        Timer {
            id: hideTimer
            interval: 500
            repeat: true
            running: window.visible && SettingsData.controlsAutoHide && !player.paused && !player.idleActive && controlsLayer.opacity > 0
            onTriggered: {
                if (window.playlistOpen || window.infoOpen || winHover.overBar() || winPress.active)
                    return;
                if (Date.now() - controlsLayer.lastActivity >= SettingsData.controlsHideDelay * 1000)
                    controlsLayer.opacity = 0;
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: window.configuredMotionMs(SettingsData.controlsFadeDurationMs)
            }
        }

        // the shared dux window header (title + window controls), forked
        // locally for the filled close button
        WindowHeader {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 12
            controls: headerControls
            title: ""
            titleAlignment: Text.AlignLeft
            actionBackgroundColor: Theme.overlaySurface
            onCloseRequested: window.performClose()

            Item {
                id: fitButtonContainer
                readonly property string enableResizeTooltip: I18n.tr("Enable window resizing in Settings", "window header fit button disabled tooltip")
                width: fitButton.implicitWidth
                height: fitButton.implicitHeight

                DActionButton {
                    id: fitButton
                    anchors.fill: parent
                    iconName: "fit_screen"
                    iconSize: Theme.iconSizeSmall
                    iconColor: Theme.surfaceVariantText
                    backgroundColor: Theme.overlaySurface
                    tooltipText: SettingsData.resizeWindowToVideo ? I18n.tr("Fit window to video", "window header fit button tooltip") : fitButtonContainer.enableResizeTooltip
                    enabled: player.hasVideo && SettingsData.resizeWindowToVideo
                    onClicked: window.fitWindowToVideo()
                }

                MouseArea {
                    id: fitDisabledHover
                    anchors.fill: parent
                    enabled: !SettingsData.resizeWindowToVideo
                    hoverEnabled: enabled
                    acceptedButtons: Qt.NoButton
                }

                DTooltipHost {
                    text: fitButtonContainer.enableResizeTooltip
                    target: fitButton
                    hoverArea: fitDisabledHover
                    enabled: !SettingsData.resizeWindowToVideo
                }
            }
        }

        ControlsBar {
            id: controlsBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            player: player
            infoOpen: window.infoOpen
            playlistOpen: window.playlistOpen
            aspectModeText: window.aspectModeLabel(window.aspectModes[window.aspectModeIndex].value)
            aspectEntries: window.aspectEntries
            onOpenFileRequested: openDialog.open()
            onInfoToggleRequested: window.infoOpen = !window.infoOpen
            onPlaylistToggleRequested: window.playlistOpen = !window.playlistOpen
            onAspectModeRequested: value => window.selectAspectMode(value)
            onSettingsRequested: {
                if (window.settingsWindow)
                    window.settingsWindow.show();
            }
        }
    }

    PlaylistPanel {
        Keys.onPressed: event => window.handleKey(event)
        anchors.top: parent.top
        anchors.topMargin: header.height + 24
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: controlsBar.height + 24
        open: window.playlistOpen
        player: player
        onCloseRequested: window.playlistOpen = false
    }

    InfoPanel {
        id: infoPanel
        Keys.onPressed: event => window.handleKey(event)
        anchors.top: parent.top
        anchors.topMargin: header.height + 24
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: controlsBar.height + 24
        open: window.infoOpen
        player: player
        onCloseRequested: window.infoOpen = false
    }

    // whole-window drop target: topmost so neither the click surface nor the
    // video output can occlude it; plain Item input-transparency keeps clicks
    // flowing to whatever is underneath.
    DropArea {
        anchors.fill: parent
        z: 1001
        onDropped: drop => {
            if (!drop.hasUrls)
                return;
            const urls = drop.urls.map(u => u.toString());
            window.openUrls(urls);
            drop.acceptProposedAction();
        }
    }

    // Passive input monitor: fast motion and presses count as activity,
    // slow sensor drift does not. Handlers stay directly on the window content:
    // a covering item above the controls blocks their hover state.
    HoverHandler {
        id: winHover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property point anchor: Qt.point(-1000, -1000)

        function distanceFromAnchor() {
            const dx = point.position.x - anchor.x;
            const dy = point.position.y - anchor.y;
            return Math.sqrt(dx * dx + dy * dy);
        }

        onPointChanged: {
            const velocity = point.velocity;
            const speed = Math.sqrt(velocity.x * velocity.x + velocity.y * velocity.y);
            if (speed > 40 && distanceFromAnchor() > 8) {
                controlsLayer.reveal();
                anchor = point.position;
            }
        }

        // controlsLayer's children coordinates match ours (both fill the
        // window), so the bar hit-tests are plain rect checks.
        function overBar() {
            if (!hovered)
                return false;
            const p = point.position;
            if (p.x < 12 || p.x > controlsLayer.width - 12)
                return false;
            if (p.y >= 12 && p.y <= 12 + header.height)
                return true;
            return p.y >= controlsLayer.height - 12 - controlsBar.height && p.y <= controlsLayer.height - 12;
        }
    }

    PointHandler {
        id: winPress
        onActiveChanged: {
            if (active) {
                controlsLayer.reveal();
                return;
            }
            stage.forceActiveFocus();
        }
    }
}
