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
    property string osdText: ""
    property bool playlistOpen: false
    property bool infoOpen: false

    title: player.mediaTitle !== "" ? player.mediaTitle : "Dux Video"
    implicitWidth: 960
    implicitHeight: 560
    minimumSize: Qt.size(420, 260)
    color: "black"
    surfaceFormat.opaque: false

    // One close path for the header button and compositor-driven closes
    // (super+q et al.): quickshell turns a compositor close into a hide, so
    // close-to-tray is already done when this fires; otherwise quit.
    function performClose() {
        if (SettingsData.closeToTray && DuxVideoService.trayActive)
            window.visible = false;
        else
            DuxVideoService.quit();
    }

    onClosed: performClose()

    property bool volumeRestored: false

    function restoreVolume() {
        if (volumeRestored || !player.ready)
            return;
        volumeRestored = true;
        if (SettingsData.rememberVolume && SettingsData.lastVolume >= 0)
            player.setVolume(SettingsData.lastVolume);
    }

    Component.onCompleted: {
        if (!SettingsData.controlsAutoHide)
            controlsLayer.reveal();
        restoreVolume();
        if (DuxVideoService.connected)
            reportNow(true);
    }

    // Entering fullscreen briefly reveals the floating strips before autohide.
    onFullscreenChanged: {
        if (window.fullscreen)
            controlsLayer.reveal();
        reportNow();
    }
    // Hidden playback is never wanted: every hide path (close-to-tray,
    // Escape, ui.hide) lands here. Showing again does not auto-resume.
    onVisibleChanged: {
        if (!window.visible)
            player.setPaused(true);
        reportNow();
    }
    onPlaylistOpenChanged: reportNow()
    onInfoOpenChanged: reportNow()
    onZoomFactorChanged: reportNow()
    onAspectModeIndexChanged: reportNow()

    FloatingWindowControls {
        id: windowControls
        targetWindow: window
    }

    // For a player, the header's expand glyph means mpv-style fullscreen,
    // not window maximize — remap tryToggleMaximize accordingly.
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
            const urls = [];
            for (const path of paths)
                urls.push(FilePaths.toFileUrl(path));
            window.openUrls(urls, false);
        }
    }

    function showOsd(text) {
        osdText = text;
        osdTimer.restart();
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

    // ---- daemon commands -----------------------------------------------------

    function handleCommand(data) {
        switch (data.action) {
        case "open":
            openUrls(data.urls || [], data.append === true);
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
        case "next":
            player.playlistNext();
            break;
        case "prev":
            player.playlistPrev();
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
        case "frameStep":
            player.frameStep();
            break;
        case "frameBackStep":
            player.frameBackStep();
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
        case "shuffle":
            player.setShuffle(data.value === true);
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
        case "command":
            if (Array.isArray(data.args))
                player.command(data.args);
            break;
        case "quit":
            Qt.quit();
            break;
        }
    }

    function openUrls(urls, append) {
        if (urls.length === 0)
            return;
        if (append) {
            for (const u of urls)
                player.openAppend(u);
            return;
        }
        player.open(urls[0]);
        for (let i = 1; i < urls.length; i++)
            player.openAppend(urls[i]);
    }

    function isImagePlayback() {
        const tracks = player.trackList || [];
        for (const track of tracks) {
            if (track.type !== "video" || track.selected !== true)
                continue;
            return track.image === true;
        }
        return false;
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
            "playlistPos": player.playlistPos,
            "playlistCount": player.playlistCount,
            "videoParams": player.videoParams,
            "loopFile": player.loopFile,
            "loopPlaylist": player.loopPlaylist,
            "shuffle": player.shuffle,
            "hasVideo": player.hasVideo,
            "seeking": player.seeking,
            "pausedForCache": player.pausedForCache,
            "cacheBufferingState": player.cacheBufferingState,
            "audioId": player.audioId,
            "subtitleId": player.subtitleId,
            "subVisibility": player.subVisibility,
            "hwdecCurrent": player.hwdecCurrent,
            "hwdecConfigured": player.hwdecConfigured,
            "windowVisible": window.visible,
            "fullscreen": window.fullscreen,
            "playlistPanelOpen": window.playlistOpen,
            "infoPanelOpen": window.infoOpen,
            "zoomFactor": window.zoomFactor,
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
        function onReadyChanged() { window.restoreVolume(); }
        function onPausedChanged() {
            window.reportNow();
        }
        function onPathChanged() { window.reportNow(); }
        function onIdleActiveChanged() {
            window.reportNow();
        }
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
        function onSeekingChanged() { window.reportNow(); }
        function onPausedForCacheChanged() { window.reportNow(); }
        function onCacheBufferingStateChanged() { window.reportNow(); }
        function onAudioIdChanged() { window.reportNow(); }
        function onSubtitleIdChanged() { window.reportNow(); }
        function onSubVisibilityChanged() { window.reportNow(); }
        function onLoopFileChanged() { window.reportNow(); }
        function onLoopPlaylistChanged() { window.reportNow(); }
        function onShuffleChanged() { window.reportNow(); }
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

        MpvItem {
            id: player
            anchors.centerIn: parent
            width: {
                if (videoAspect <= 0)
                    return stage.width;
                return Math.min(stage.width, stage.height * videoAspect) * window.zoomFactor;
            }
            height: {
                if (videoAspect <= 0)
                    return stage.height;
                return Math.min(stage.height, stage.width / videoAspect) * window.zoomFactor;
            }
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

        DropArea {
            anchors.fill: parent
            onDropped: drop => {
                if (!drop.hasUrls)
                    return;
                const urls = drop.urls.map(u => u.toString());
                window.openUrls(urls, false);
                drop.acceptProposedAction();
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

        // OSD text
        StyledText {
            id: osd
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.horizontalCenter: parent.horizontalCenter
            text: window.osdText
            color: "white"
            font.pixelSize: 26
            opacity: osdTimer.running ? 1 : 0
            style: Text.Outline
            styleColor: Qt.rgba(0, 0, 0, 0.8)

            Behavior on opacity {
                NumberAnimation { duration: 250 }
            }
        }

        Timer {
            id: osdTimer
            interval: 1200
        }
    }

    Shortcut {
        sequence: "Escape"
        onActivated: window.escapePressed()
    }

    function toggleFullscreen() {
        window.fullscreen = !window.fullscreen;
    }

    // Display zoom relative to fit-size: 1 = fit (letterboxed), >1 = crop-fill
    property real zoomFactor: 1

    property var aspectModes: [
        { label: "Original", value: "no" },
        { label: "16:9", value: "16:9" },
        { label: "4:3", value: "4:3" },
        { label: "2.35:1", value: "2.35:1" },
        { label: "Stretch", value: "-1" }
    ]
    property int aspectModeIndex: 0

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

    // Size the window to the video aspect once it is known — this covers the
    // file passed on the command line as well as anything opened later. The
    // params arrive asynchronously after file-loaded, which is why fitting on
    // the aspect change instead of the load event avoids the race.
    onVideoAspectChanged: {
        if (window.videoAspect > 0 && player.hasVideo && SettingsData.autoFitWindow)
            window.trimWindowToVideo();
    }

    function fitWindowToVideo() {
        if (window.videoAspect <= 0)
            return;
        if (window.zoomFactor !== 1) {
            window.zoomFactor = 1;
            showOsd(I18n.tr("Fit video"));
            return;
        }
        // Floating window: resize trims the bars. Tiled: the compositor ignores
        // the request, so fitCheck falls back to crop-zoom.
        trimWindowToVideo();
        fitCheck.restart();
        showOsd(I18n.tr("Fit to video"));
    }

    function zoomBy(factor) {
        window.zoomFactor = Math.max(0.25, Math.min(4, window.zoomFactor * factor));
        showOsd(I18n.tr("Zoom") + " " + window.zoomFactor.toFixed(2) + "x");
    }

    function cycleAspect() {
        aspectModeIndex = (aspectModeIndex + 1) % aspectModes.length;
        const mode = aspectModes[aspectModeIndex];
        player.setMpvProperty("video-aspect-override", mode.value);
        showOsd(I18n.tr("Aspect") + " " + mode.label);
    }

    Timer {
        id: fitCheck
        interval: 300
        onTriggered: {
            if (window.videoAspect <= 0 || stage.height <= 0)
                return;
            const stageAspect = stage.width / stage.height;
            if (Math.abs(stageAspect - window.videoAspect) > 0.02)
                window.zoomFactor = Math.max(window.videoAspect / stageAspect, stageAspect / window.videoAspect);
        }
    }

    function escapePressed() {
        if (settingsDialog.opened)
            settingsDialog.opened = false;
        else if (aboutDialog.opened)
            aboutDialog.opened = false;
        else if (window.fullscreen)
            window.fullscreen = false;
        else if (infoOpen)
            infoOpen = false;
        else if (playlistOpen)
            playlistOpen = false;
        else if (SettingsData.closeToTray && DuxVideoService.trayActive)
            window.visible = false;
    }

    function handleKey(event) {
        switch (event.key) {
        case Qt.Key_Space:
        case Qt.Key_K:
            player.togglePause();
            showOsd(player.paused ? I18n.tr("Pause") : I18n.tr("Play"));
            break;
        case Qt.Key_Left:
            if (isImagePlayback()) {
                player.playlistPrev();
                break;
            }
            player.seekRelative(event.modifiers & Qt.ShiftModifier ? -1 : -SettingsData.seekStep);
            showOsd(fmtTime(player.position) + " / " + fmtTime(player.duration));
            break;
        case Qt.Key_Right:
            if (isImagePlayback()) {
                player.playlistNext();
                break;
            }
            player.seekRelative(event.modifiers & Qt.ShiftModifier ? 1 : SettingsData.seekStep);
            showOsd(fmtTime(player.position) + " / " + fmtTime(player.duration));
            break;
        case Qt.Key_Down:
            player.seekRelative(-60);
            break;
        case Qt.Key_Up:
            player.seekRelative(60);
            break;
        case Qt.Key_M:
            player.setMuted(!player.muted);
            showOsd(player.muted ? I18n.tr("Muted") : I18n.tr("Volume") + " " + Math.round(player.volume) + "%");
            break;
        case Qt.Key_F:
            toggleFullscreen();
            break;
        case Qt.Key_L:
            player.setLoop(player.loopFile === "inf" ? "no" : "file");
            showOsd(player.loopFile === "inf" ? I18n.tr("Loop off") : I18n.tr("Loop file"));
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
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            zoomBy(1.25);
            break;
        case Qt.Key_Minus:
            zoomBy(0.8);
            break;
        case Qt.Key_0:
            if (window.zoomFactor !== 1) {
                window.zoomFactor = 1;
                showOsd(I18n.tr("Zoom") + " 1.00x");
            }
            break;
        case Qt.Key_Period:
            player.frameStep();
            break;
        case Qt.Key_Comma:
            if (event.modifiers & Qt.ControlModifier) {
                settingsDialog.opened = true;
                break;
            }
            player.frameBackStep();
            break;
        case Qt.Key_BracketLeft:
            player.setSpeed(Math.max(0.25, player.speed / 1.1));
            showOsd(I18n.tr("Speed") + " " + player.speed.toFixed(2) + "x");
            break;
        case Qt.Key_BracketRight:
            player.setSpeed(Math.min(8, player.speed * 1.1));
            showOsd(I18n.tr("Speed") + " " + player.speed.toFixed(2) + "x");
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
            if (event.modifiers & Qt.ControlModifier) {
                window.zoomBy(event.angleDelta.y > 0 ? 1.1 : 0.9);
                return;
            }
            const delta = event.angleDelta.y > 0 ? SettingsData.volumeStep : -SettingsData.volumeStep;
            player.setVolume(Math.max(0, Math.min(100, player.volume + delta)));
            window.showOsd(I18n.tr("Volume") + " " + Math.round(player.volume) + "%");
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
                if (window.playlistOpen || window.infoOpen || aboutDialog.opened || settingsDialog.opened || winHover.overBar() || winPress.active)
                    return;
                if (Date.now() - controlsLayer.lastActivity >= 3000)
                    controlsLayer.opacity = 0;
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.motionMs(200)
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
            title: player.mediaTitle
            titleAlignment: Text.AlignLeft
            actionBackgroundColor: Theme.overlaySurface
            onCloseRequested: window.performClose()

            DActionButton {
                iconName: "settings"
                iconColor: Theme.surfaceVariantText
                backgroundColor: Theme.overlaySurface
                tooltipText: I18n.tr("Settings", "settings button tooltip")
                onClicked: settingsDialog.opened = true
            }

            DActionButton {
                iconName: "info"
                iconColor: Theme.surfaceVariantText
                backgroundColor: Theme.overlaySurface
                tooltipText: I18n.tr("About Dux Video", "about button tooltip")
                onClicked: aboutDialog.opened = true
            }
        }

        ControlsBar {
            id: controlsBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            player: player
            onPlaylistToggleRequested: window.playlistOpen = !window.playlistOpen
            onOpenFileRequested: openDialog.open()
            onInfoToggleRequested: window.infoOpen = !window.infoOpen
            onFitToVideoRequested: window.fitWindowToVideo()
            onAspectCycleRequested: window.cycleAspect()
            onZoomInRequested: window.zoomBy(1.25)
            onZoomOutRequested: window.zoomBy(0.8)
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

    AboutDialog {
        id: aboutDialog
        anchors.fill: parent
        z: 1001
    }

    SettingsDialog {
        id: settingsDialog
        anchors.fill: parent
        z: 1002
    }

    // Passive input monitor: fast motion and presses count as activity,
    // slow sensor drift does not.
    Item {
        anchors.fill: parent
        z: 1000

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
}
