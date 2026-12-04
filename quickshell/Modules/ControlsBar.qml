pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import qs.Common
import qs.DCommon.Widgets
import qs.Services

Rectangle {
    id: bar

    required property var player
    signal playlistToggleRequested
    signal infoToggleRequested
    signal openFileRequested
    signal fitToVideoRequested
    signal aspectCycleRequested
    signal zoomInRequested
    signal zoomOutRequested

    readonly property bool compact: width < 860
    readonly property bool tight: width < 610

    height: layout.implicitHeight + 14
    radius: Theme.cornerRadiusL
    color: Theme.overlaySurface
    border.width: 1
    border.color: Theme.outlineMedium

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

    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 6
        anchors.bottomMargin: 8
        spacing: 0

        // seek slider across the top edge
        DSlider {
            id: seekSlider
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            minimum: 0
            maximum: 1000
            step: 1
            showValue: false
            enabled: player.duration > 0

            // value is driven imperatively: a property binding here would be
            // destroyed by the first imperative commit() inside DSlider.
            function sync() {
                if (!isDragging)
                    value = player.duration > 0 ? Math.round(player.position / player.duration * 1000) : 0;
            }

            onSliderDragFinished: finalValue => {
                player.seekPercent(finalValue / 10);
            }

            Connections {
                target: player
                function onPositionChanged() { seekSlider.sync(); }
                function onDurationChanged() { seekSlider.sync(); }
            }
        }

        RowLayout {
            id: buttonRow
            Layout.fillWidth: true
            spacing: 4

            DIconButton {
                iconName: "skip_previous"
                enabled: player.playlistPos > 0
                onClicked: player.playlistPrev()
            }
            DIconButton {
                iconName: player.paused ? "play_arrow" : "pause"
                variant: "filled"
                onClicked: player.togglePause()
            }
            DIconButton {
                iconName: "skip_next"
                enabled: player.playlistPos < player.playlistCount - 1
                onClicked: player.playlistNext()
            }
            DIconButton {
                iconName: "stop"
                enabled: !player.idleActive
                visible: !bar.compact
                onClicked: player.stop()
            }

            StyledText {
                text: bar.tight ? bar.fmtTime(player.position) : bar.fmtTime(player.position) + " / " + bar.fmtTime(player.duration)
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                Layout.leftMargin: 6
            }

            Item { Layout.fillWidth: true }

            DIconButton {
                iconName: player.muted ? "volume_off" : (player.volume > 50 ? "volume_up" : "volume_down")
                onClicked: player.setMuted(!player.muted)
            }
            DSlider {
                id: volumeSlider
                visible: !bar.tight
                Layout.preferredWidth: 90
                minimum: 0
                maximum: 100
                showValue: false

                function sync() {
                    if (!isDragging)
                        value = Math.round(player.volume);
                }

                onSliderDragFinished: finalValue => player.setVolume(finalValue)
                onSliderValueChanged: v => { if (isDragging) player.setVolume(v); }

                Connections {
                    target: player
                    function onVolumeChanged() { volumeSlider.sync(); }
                }
            }

            StyledText {
                visible: !bar.compact
                text: player.speed !== 1 ? player.speed.toFixed(2) + "x" : ""
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeXSmall
                Layout.leftMargin: 6
            }

            DIconButton {
                iconName: "shuffle"
                checkable: true
                checked: player.shuffle
                visible: !bar.tight
                onClicked: player.setShuffle(!player.shuffle)
            }
            DIconButton {
                iconName: player.loopFile === "inf" ? "repeat_one" : "repeat"
                checkable: true
                checked: player.loopFile === "inf" || player.loopPlaylist === "inf"
                visible: !bar.tight
                onClicked: {
                    if (player.loopFile === "inf")
                        player.setLoop("no");
                    else
                        player.setLoop("file");
                }
            }
            DIconButton {
                iconName: "aspect_ratio"
                visible: !bar.compact
                tooltipText: "Aspect ratio"
                enabled: player.hasVideo
                onClicked: bar.aspectCycleRequested()
            }
            DIconButton {
                iconName: "zoom_out"
                visible: !bar.compact
                tooltipText: "Zoom out"
                enabled: player.hasVideo
                onClicked: bar.zoomOutRequested()
            }
            DIconButton {
                iconName: "zoom_in"
                visible: !bar.compact
                tooltipText: "Zoom in"
                enabled: player.hasVideo
                onClicked: bar.zoomInRequested()
            }
            DIconButton {
                iconName: "fit_screen"
                visible: !bar.compact
                tooltipText: "Fit window to video"
                enabled: player.hasVideo
                onClicked: bar.fitToVideoRequested()
            }
            DIconButton {
                iconName: "info"
                onClicked: bar.infoToggleRequested()
            }
            DIconButton {
                iconName: "playlist_play"
                onClicked: bar.playlistToggleRequested()
            }
            DIconButton {
                iconName: "file_open"
                tooltipText: "Open file"
                onClicked: bar.openFileRequested()
            }
        }
    }
}
