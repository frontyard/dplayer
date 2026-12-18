pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Common
import qs.DCommon.Widgets

Rectangle {
    id: bar

    required property var player
    property bool infoOpen: false
    property bool playlistOpen: false
    property string aspectModeText: ""
    property var aspectEntries: []
    signal playlistToggleRequested
    signal infoToggleRequested
    signal openFileRequested
    signal aspectModeRequested(string value)
    signal settingsRequested

    readonly property real horizontalPadding: Theme.spacingM * 2
    readonly property real controlSpacing: Theme.spacingXS
    readonly property real timeSpacing: Theme.spacingM
    readonly property real volumeSliderWidth: 90
    readonly property string positionText: fmtTime(player.position)
    readonly property string durationText: fmtTime(player.duration)
    readonly property string fullTimeText: positionText + " / " + durationText
    readonly property string speedText: player.speed !== 1 ? I18n.tr("%1×", "playback speed").arg(player.speed.toFixed(2)) : ""
    readonly property real actionWidth: openButton.implicitWidth
    readonly property bool playlistNavigable: player.playlistCount > 1
    readonly property int transportSmallButtons: playlistNavigable ? 4 : 2
    readonly property real transportWidth: Style.buttonHeightXS * transportSmallButtons + playButton.implicitWidth + controlSpacing * transportSmallButtons
    readonly property real fullTimeWidth: Math.ceil(fullTimeMeasure.implicitWidth)
    readonly property real shortTimeWidth: Math.ceil(shortTimeMeasure.implicitWidth)
    readonly property real speedWidth: Math.ceil(speedMeasure.implicitWidth)

    function itemsWidth(itemCount, fixedWidth, buttonCount) {
        if (itemCount <= 0)
            return 0;
        return fixedWidth + buttonCount * actionWidth + (itemCount - 1) * controlSpacing;
    }

    function requirement(leftWidth, rightWidth, timeWidth, centerWidth) {
        const leftSpace = leftWidth * 2 + controlSpacing * 2;
        const rightSpace = rightWidth * 2 + timeWidth * 2 + controlSpacing * 2 + timeSpacing * 2;
        return horizontalPadding + centerWidth + Math.max(leftSpace, rightSpace);
    }

    // track pickers only exist when there is a choice to make
    readonly property bool audioPickable: player.audioTrackCount > 1
    readonly property bool subsPickable: player.subtitleTrackCount > 0
    readonly property int audioItems: audioPickable ? 1 : 0
    readonly property int subsItems: subsPickable ? 1 : 0

    readonly property real leftFullWidth: itemsWidth(3, volumeSliderWidth, 2)
    readonly property real leftCompactWidth: leftFullWidth
    readonly property real leftTightWidth: itemsWidth(2, 0, 2)
    readonly property real leftSmallWidth: leftTightWidth
    readonly property real rightFullWidth: itemsWidth(4 + audioItems + subsItems, speedWidth, 3 + audioItems + subsItems)
    readonly property real rightCompactWidth: itemsWidth(3 + audioItems + subsItems, 0, 3 + audioItems + subsItems)
    readonly property real rightTightWidth: itemsWidth(2, 0, 2)
    readonly property real rightSmallWidth: rightTightWidth

    readonly property real microTransportWidth: transportWidth - (Style.buttonHeightXS + controlSpacing) * 2
    readonly property real fullRequirement: requirement(leftFullWidth, rightFullWidth, fullTimeWidth, transportWidth)
    readonly property real compactRequirement: requirement(leftCompactWidth, rightCompactWidth, shortTimeWidth, transportWidth)
    readonly property real tightRequirement: requirement(leftTightWidth, rightTightWidth, shortTimeWidth, transportWidth)
    readonly property real microRequirement: requirement(leftTightWidth, rightTightWidth, shortTimeWidth, microTransportWidth)
    readonly property real smallRequirement: requirement(leftSmallWidth, rightSmallWidth, shortTimeWidth, microTransportWidth)

    // Progressive hiding as the bar narrows, least essential first.
    readonly property bool compact: width < fullRequirement
    readonly property bool tight: width < compactRequirement
    readonly property bool micro: width < tightRequirement
    readonly property bool small: width < microRequirement

    height: layout.implicitHeight + 14
    radius: Theme.cornerRadiusL
    color: Theme.overlaySurface
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true
    border.width: 1
    border.color: Theme.outlineMedium
    clip: true

    // never focused: buttons are clicked or bypassed via keyboard shortcuts, and a
    // lingering focus tint reads as a phantom "on" state next to the real toggles
    component BarButton: DIconButton {
        focusPolicy: Qt.NoFocus
        tooltipSide: "top"
        y: Math.round((parent.height - height) / 2)
    }

    // Rows do not reliably re-position children on visibility changes in the shell runtime.
    function relayoutControls() {
        leftControls.forceLayout();
        centerControls.forceLayout();
        rightControls.forceLayout();
    }

    function queueControlsLayout() {
        Qt.callLater(relayoutControls);
    }

    onCompactChanged: queueControlsLayout()
    onTightChanged: queueControlsLayout()
    onSmallChanged: queueControlsLayout()
    onMicroChanged: queueControlsLayout()
    onPlaylistNavigableChanged: queueControlsLayout()
    onAudioPickableChanged: queueControlsLayout()
    onSubsPickableChanged: queueControlsLayout()
    onActionWidthChanged: queueControlsLayout()
    onTransportWidthChanged: queueControlsLayout()
    onFullTimeWidthChanged: queueControlsLayout()
    onShortTimeWidthChanged: queueControlsLayout()
    onSpeedWidthChanged: queueControlsLayout()

    function seekIcon(backward) {
        switch (SettingsData.seekStep) {
        case 5:
        case 10:
        case 30:
            return (backward ? "replay_" : "forward_") + SettingsData.seekStep;
        default:
            return backward ? "replay" : "forward_media";
        }
    }

    function wideTimeText(text) {
        return text.replace(/[0-9]/g, "8");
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

    StyledText {
        id: fullTimeMeasure
        visible: false
        text: bar.wideTimeText(bar.durationText) + " / " + bar.durationText
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.NoWrap
    }

    StyledText {
        id: shortTimeMeasure
        visible: false
        text: bar.wideTimeText(bar.durationText)
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.NoWrap
    }

    StyledText {
        id: speedMeasure
        visible: false
        text: bar.speedText
        font.pixelSize: Theme.fontSizeXSmall
        wrapMode: Text.NoWrap
    }

    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.leftMargin: Theme.spacingM
        anchors.rightMargin: Theme.spacingM
        anchors.topMargin: 6
        anchors.bottomMargin: 8
        spacing: 0

        // seek slider across the top edge; media playback direction stays LTR in RTL
        DSlider {
            id: seekSlider
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            LayoutMirroring.enabled: false
            minimum: 0
            maximum: 1000
            step: 1
            // value tooltip only while actually scrubbing, showing the time
            // being dragged to (showValue is bound to the drag state)
            showValue: isDragging
            enabled: player.duration > 0

            function formatValue(v) {
                return bar.fmtTime(player.duration * v / 1000);
            }

            // value is driven imperatively: a property binding here would be
            // destroyed by the first imperative commit() inside DSlider.
            function sync() {
                if (!isDragging)
                    value = player.duration > 0 ? Math.round(player.position / player.duration * 1000) : 0;
            }

            // position/duration never change in the idle player, so without an
            // initial sync the slider would sit at the DSlider default
            Component.onCompleted: sync()

            onSliderDragFinished: finalValue => {
                player.seekPercent(finalValue / 10);
            }

            Connections {
                target: player
                function onPositionChanged() { seekSlider.sync(); }
                function onDurationChanged() { seekSlider.sync(); }
            }
        }

        Item {
            id: buttonRow
            Layout.fillWidth: true
            implicitHeight: Math.max(leftControls.implicitHeight, centerControls.implicitHeight, rightControls.implicitHeight)

            Row {
                id: leftControls
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: implicitWidth
                height: implicitHeight
                spacing: bar.controlSpacing

                BarButton {
                    iconName: "playlist_play"
                    tooltipText: I18n.tr("Playlist", "controls bar tooltip")
                    checkable: true
                    checked: bar.playlistOpen
                    onClicked: bar.playlistToggleRequested()
                }
                BarButton {
                    iconName: player.muted ? "volume_off" : (player.volume > 50 ? "volume_up" : "volume_down")
                    tooltipText: player.muted ? I18n.tr("Unmute", "controls bar tooltip") : I18n.tr("Mute", "controls bar tooltip")
                    onClicked: player.toggleMuted()
                }
                DSlider {
                    id: volumeSlider
                    visible: !bar.tight
                    y: Math.round((parent.height - height) / 2)
                    width: bar.volumeSliderWidth
                    minimum: 0
                    maximum: 100
                    showValue: isDragging
                    unit: "%"

                    function sync() {
                        if (!isDragging)
                            value = Math.round(player.volume);
                    }

                    onSliderDragFinished: finalValue => player.setVolume(finalValue)
                    onSliderValueChanged: v => { if (isDragging) player.setVolume(v, false); }

                    Connections {
                        target: player
                        function onVolumeChanged() { volumeSlider.sync(); }
                    }
                }
            }

            Row {
                id: centerControls
                LayoutMirroring.enabled: false
                LayoutMirroring.childrenInherit: true
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                width: implicitWidth
                height: implicitHeight
                spacing: bar.controlSpacing

                BarButton {
                    iconName: "skip_previous"
                    tooltipText: I18n.tr("Previous in playlist", "controls bar tooltip")
                    visible: bar.playlistNavigable
                    enabled: player.playlistPos > 0
                    variant: "tonal"
                    buttonSize: Style.buttonHeightXS
                    width: buttonSize
                    iconSize: Style.iconSizeSmall
                    onClicked: player.playlistPrev()
                }
                BarButton {
                    iconName: bar.seekIcon(true)
                    tooltipText: I18n.tr("Seek backward", "controls bar tooltip")
                    enabled: !player.idleActive
                    visible: !bar.micro
                    variant: "tonal"
                    buttonSize: Style.buttonHeightXS
                    width: buttonSize
                    iconSize: Style.iconSizeSmall
                    onClicked: player.seekRelative(-SettingsData.seekStep)
                }
                BarButton {
                    id: playButton
                    iconName: player.paused ? "play_arrow" : "pause"
                    tooltipText: player.paused ? I18n.tr("Play", "controls bar tooltip") : I18n.tr("Pause", "controls bar tooltip")
                    variant: "filled"
                    onClicked: player.togglePause()
                }
                BarButton {
                    iconName: bar.seekIcon(false)
                    tooltipText: I18n.tr("Seek forward", "controls bar tooltip")
                    enabled: !player.idleActive
                    visible: !bar.micro
                    variant: "tonal"
                    buttonSize: Style.buttonHeightXS
                    width: buttonSize
                    iconSize: Style.iconSizeSmall
                    onClicked: player.seekRelative(SettingsData.seekStep)
                }
                BarButton {
                    iconName: "skip_next"
                    tooltipText: I18n.tr("Next in playlist", "controls bar tooltip")
                    visible: bar.playlistNavigable
                    enabled: player.playlistPos < player.playlistCount - 1 || player.loopPlaylist === "inf"
                    variant: "tonal"
                    buttonSize: Style.buttonHeightXS
                    width: buttonSize
                    iconSize: Style.iconSizeSmall
                    onClicked: player.playlistNext()
                }
            }

            StyledText {
                id: timeText
                LayoutMirroring.enabled: false
                anchors.left: centerControls.right
                anchors.leftMargin: bar.timeSpacing
                anchors.verticalCenter: parent.verticalCenter
                text: bar.compact ? bar.positionText : bar.fullTimeText
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.NoWrap
            }

            Row {
                id: rightControls
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: implicitWidth
                height: implicitHeight
                spacing: bar.controlSpacing

                StyledText {
                    visible: !bar.compact
                    text: bar.speedText
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeXSmall
                    y: Math.round((parent.height - height) / 2)
                }
                BarButton {
                    id: audioTrackButton
                    iconName: "audiotrack"
                    tooltipText: I18n.tr("Audio track", "controls bar tooltip")
                    visible: !bar.tight && bar.audioPickable
                    onClicked: audioMenu.openAbove(audioTrackButton)

                    // track count badge
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: -2
                        anchors.topMargin: -2
                        width: 15
                        height: 15
                        radius: 8
                        color: Theme.primary

                        StyledText {
                            anchors.centerIn: parent
                            text: player.audioTrackCount
                            color: Theme.primaryText
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }
                }
                BarButton {
                    id: subtitleButton
                    iconName: "subtitles"
                    tooltipText: I18n.tr("Subtitles", "controls bar tooltip")
                    visible: !bar.tight && bar.subsPickable
                    onClicked: subtitleMenu.openAbove(subtitleButton)

                    Rectangle {
                        visible: player.subtitleTrackCount > 1
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: -2
                        anchors.topMargin: -2
                        width: 15
                        height: 15
                        radius: 8
                        color: Theme.primary

                        StyledText {
                            anchors.centerIn: parent
                            text: player.subtitleTrackCount
                            color: Theme.primaryText
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }
                }
                BarButton {
                    iconName: "info"
                    tooltipText: I18n.tr("Media information", "controls bar tooltip")
                    checkable: true
                    checked: bar.infoOpen
                    visible: !bar.tight
                    onClicked: bar.infoToggleRequested()
                }
                BarButton {
                    id: openButton
                    iconName: "file_open"
                    tooltipText: I18n.tr("Open file", "controls bar tooltip")
                    onClicked: bar.openFileRequested()
                }
                BarButton {
                    id: playbackMenuButton
                    iconName: "more_vert"
                    tooltipText: I18n.tr("Playback options", "controls bar tooltip")
                    onClicked: playbackMenu.openAbove(playbackMenuButton)
                }
            }
        }
    }

    DMenu {
        id: playbackMenu

        function openAbove(anchor) {
            parent = anchor;
            const anchorX = anchor.mapToItem(null, 0, 0).x;
            if (I18n.isRtl) {
                const fitsLeft = anchorX + anchor.width - width >= Style.menuScreenMargin;
                x = fitsLeft ? anchor.width - width : 0;
            } else {
                const fitsRight = anchorX + width + Style.menuScreenMargin <= anchor.Window.width;
                x = fitsRight ? 0 : anchor.width - width;
            }
            y = Qt.binding(() => -height - 8);
            open();
        }

        DMenuItem {
            visible: bar.playlistNavigable
            iconName: "shuffle"
            text: I18n.tr("Shuffle", "playback options menu item")
            checked: player.shuffle
            onClicked: {
                playbackMenu.close();
                player.setShuffle(!player.shuffle);
            }
        }
        DMenuItem {
            iconName: "repeat_one"
            text: I18n.tr("Loop file", "playback options menu item")
            checked: player.loopFile === "inf"
            onClicked: {
                playbackMenu.close();
                player.toggleLoopFile();
            }
        }
        DMenuDivider {}
        DMenuItem {
            visible: bar.micro
            iconName: bar.seekIcon(true)
            text: I18n.tr("Seek backward", "playback options menu item")
            enabled: !player.idleActive
            onClicked: {
                playbackMenu.close();
                player.seekRelative(-SettingsData.seekStep);
            }
        }
        DMenuItem {
            visible: bar.micro
            iconName: bar.seekIcon(false)
            text: I18n.tr("Seek forward", "playback options menu item")
            enabled: !player.idleActive
            onClicked: {
                playbackMenu.close();
                player.seekRelative(SettingsData.seekStep);
            }
        }
        DMenuItem {
            id: overflowAudioRow
            visible: bar.tight && bar.audioPickable
            iconName: "audiotrack"
            text: I18n.tr("Audio track", "playback options menu item")
            submenu: true
            trailingIconName: I18n.isRtl ? "chevron_left" : "chevron_right"
            onClicked: playbackMenu.openSubmenu(audioMenu, overflowAudioRow)
        }
        DMenuItem {
            id: overflowSubtitleRow
            visible: bar.tight && bar.subsPickable
            iconName: "subtitles"
            text: I18n.tr("Subtitles", "playback options menu item")
            submenu: true
            trailingIconName: I18n.isRtl ? "chevron_left" : "chevron_right"
            onClicked: playbackMenu.openSubmenu(subtitleMenu, overflowSubtitleRow)
        }
        DMenuItem {
            visible: bar.tight
            iconName: "info"
            text: I18n.tr("Media information", "playback options menu item")
            checked: bar.infoOpen
            onClicked: {
                playbackMenu.close();
                bar.infoToggleRequested();
            }
        }
        DMenuDivider {}
        DMenuItem {
            id: aspectRow
            iconName: "aspect_ratio"
            text: I18n.tr("Aspect ratio", "playback options menu item")
            shortcutText: bar.aspectModeText
            enabled: player.hasVideo
            submenu: true
            trailingIconName: I18n.isRtl ? "chevron_left" : "chevron_right"
            onClicked: playbackMenu.openSubmenu(aspectMenu, aspectRow)
        }
        DMenuDivider {}
        DMenuItem {
            iconName: "settings"
            text: I18n.tr("Settings", "playback options menu item")
            onClicked: {
                playbackMenu.close();
                bar.settingsRequested();
            }
        }
    }

    DMenu {
        id: aspectMenu

        Repeater {
            model: bar.aspectEntries

            DMenuItem {
                required property var modelData
                text: modelData.title
                checked: modelData.selected
                onClicked: {
                    aspectMenu.close();
                    bar.aspectModeRequested(modelData.value);
                }
            }
        }
    }

    TrackMenu {
        id: audioMenu
        entries: player.audioTrackEntries
        onTrackPicked: id => player.setAudioId(id)
    }

    TrackMenu {
        id: subtitleMenu
        entries: player.subtitleTrackEntries
        onTrackPicked: id => player.setSubtitleId(id)
    }
}
