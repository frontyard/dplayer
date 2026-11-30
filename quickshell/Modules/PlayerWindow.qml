pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Dialogs as Dialogs
import Quickshell
import Quickshell.Wayland
import DuxPlayer
import qs.Common
import qs.DCommon.Widgets
import qs.DCommon.Common as DC
import qs.Services

FloatingWindow {
    id: window

    readonly property var log: Log.scoped("PlayerWindow")

    readonly property var toplevel: {
        const list = ToplevelManager.toplevels?.values ?? [];
        for (const t of list) {
            if (t.appId === "co.frontyard.player")
                return t;
        }
        return null;
    }
    property real videoAspect: 0
    property string osdText: ""
    property bool playlistOpen: false
    property bool infoOpen: false

    title: player.mediaTitle !== "" ? player.mediaTitle : "Dux Player"
    implicitWidth: 960
    implicitHeight: 560
    minimumSize: Qt.size(420, 260)
    color: "black"
    surfaceFormat.opaque: false

    // Window close is app quit: tell the daemon so it can tear down cleanly.
    onClosed: DuxPlayerService.quit()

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



    Dialogs.FileDialog {
        id: openDialog
        fileMode: Dialogs.FileDialog.OpenFiles
        nameFilters: [
            I18n.tr("Media files") + " (*.mp4 *.mkv *.webm *.avi *.mpg *.mpeg *.ts *.m2ts *.m4v *.mov *.wmv *.flv *.3gp *.mp3 *.m4a *.flac *.ogg *.opus *.wav *.aac *.wma)",
            I18n.tr("All files") + " (*)"
        ]
        onAccepted: {
            const urls = [];
            for (const u of selectedFiles)
                urls.push(u.toString());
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

    function refreshVideoParams() {
        const params = player.getMpvProperty("video-params");
        if (params && params.aspect !== undefined && params.aspect !== 0)
            videoAspect = params.aspect; // -1 = aspect override "stretch": item fills stage
        else if (params && params.w > 0 && params.h > 0)
            videoAspect = params.w / params.h;
        else
            videoAspect = 0;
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

    Connections {
        target: DuxPlayerService
        function onPlayerCommand(data) {
            window.handleCommand(data);
        }
    }

    // ---- state reporting -------------------------------------------------------

    function reportNow() {
        DuxPlayerService.report({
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
            "loopFile": player.loopFile,
            "loopPlaylist": player.loopPlaylist,
            "shuffle": player.shuffle,
            "hasVideo": player.hasVideo,
            "hwdecCurrent": player.hwdecCurrent,
            "hwdecConfigured": player.hwdecConfigured
        });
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
        function onPathChanged() { window.reportNow(); window.refreshVideoParams(); }
        function onIdleActiveChanged() { window.reportNow(); }
        function onSpeedChanged() { window.reportNow(); }
        function onVolumeChanged() { window.reportNow(); }
        function onMutedChanged() { window.reportNow(); }
        function onPlaylistPosChanged() { window.reportNow(); }
        function onPlaylistCountChanged() { window.reportNow(); }
        function onLoopFileChanged() { window.reportNow(); }
        function onLoopPlaylistChanged() { window.reportNow(); }
        function onShuffleChanged() { window.reportNow(); }
        function onFileLoaded() {
            window.refreshVideoParams();
            if (SettingsData.autoFitWindow)
                window.trimWindowToVideo();
        }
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
                text: I18n.tr("Drop a file or open one with dplayer", "empty state")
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

        // hover surface: reveals controls, plays/pauses on double click
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton

            onPositionChanged: controlsLayer.reveal()
            onEntered: controlsLayer.reveal()
            onExited: { /* the autohide timer decides */ }
            onClicked: controlsLayer.reveal()
            onDoubleClicked: window.toggleFullscreen()
        }

        Keys.onPressed: event => window.handleKey(event)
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
        if (window.videoAspect <= 0)
            return;
        if (window.width / window.height > window.videoAspect)
            window.width = Math.round(window.height * window.videoAspect);
        else
            window.height = Math.round(window.width / window.videoAspect);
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
        aspectRefresh.restart();
        showOsd(I18n.tr("Aspect") + " " + mode.label);
    }

    Timer {
        id: aspectRefresh
        interval: 150
        onTriggered: window.refreshVideoParams()
    }

    Timer {
        id: fitCheck
        interval: 300
        onTriggered: {
            if (window.videoAspect <= 0)
                return;
            const winAspect = window.width / window.height;
            if (Math.abs(winAspect - window.videoAspect) > 0.02)
                window.zoomFactor = Math.max(window.videoAspect / winAspect, winAspect / window.videoAspect);
        }
    }

    function escapePressed() {
        if (window.fullscreen)
            window.fullscreen = false;
        else if (infoOpen)
            infoOpen = false;
        else if (playlistOpen)
            playlistOpen = false;
        else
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
            player.seekRelative(event.modifiers & Qt.ShiftModifier ? -1 : -5);
            showOsd(fmtTime(player.position) + " / " + fmtTime(player.duration));
            break;
        case Qt.Key_Right:
            player.seekRelative(event.modifiers & Qt.ShiftModifier ? 1 : 5);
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

    Item {
        id: controlsLayer
        anchors.fill: parent
        opacity: 1

        function reveal() {
            controlsLayer.opacity = 1;
            hideTimer.restart();
        }

        Timer {
            id: hideTimer
            interval: 3000
            running: SettingsData.controlsAutoHide && !player.paused
            onTriggered: {
                if (!window.playlistOpen)
                    controlsLayer.opacity = 0;
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.motionMs(200)
            }
        }

        // top bar: the shared dux window header (title + window controls)
        Rectangle {
            id: topBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 12
            height: header.implicitHeight
            radius: Theme.cornerRadiusL
            color: Theme.overlaySurface
            border.width: 1
            border.color: Theme.outlineMedium

            DWindowHeader {
                id: header
                anchors.fill: parent
                controls: headerControls
                title: player.mediaTitle
                titleAlignment: Text.AlignLeft
                // close hides to tray when one is hosting us; otherwise quit
                onCloseRequested: {
                    if (SettingsData.closeToTray && DuxPlayerService.trayActive)
                        window.visible = false;
                    else
                        DuxPlayerService.quit();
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
            onPlaylistToggleRequested: {
                window.playlistOpen = !window.playlistOpen;
                if (window.playlistOpen)
                    window.infoOpen = false;
            }
            onOpenFileRequested: openDialog.open()
            onInfoToggleRequested: {
                window.infoOpen = !window.infoOpen;
                if (window.infoOpen)
                    window.playlistOpen = false;
            }
            onFitToVideoRequested: window.fitWindowToVideo()
            onAspectCycleRequested: window.cycleAspect()
            onZoomInRequested: window.zoomBy(1.25)
            onZoomOutRequested: window.zoomBy(0.8)
        }

        // OSD text
        StyledText {
            id: osd
            anchors.top: parent.top
            anchors.topMargin: 60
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

    PlaylistPanel {
        anchors.top: parent.top
        anchors.topMargin: topBar.height + 24
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: controlsBar.height + 24
        open: window.playlistOpen
        player: player
        onCloseRequested: window.playlistOpen = false
    }

    InfoPanel {
        id: infoPanel
        anchors.top: parent.top
        anchors.topMargin: topBar.height + 24
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: controlsBar.height + 24
        open: window.infoOpen
        player: player
        onCloseRequested: window.infoOpen = false
    }
}
