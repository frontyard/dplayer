pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Common
import qs.DCommon.Widgets
import qs.Services

Rectangle {
    id: panel

    required property var player
    property bool open: false
    signal closeRequested

    visible: open
    onOpenChanged: {
        if (open)
            Qt.callLater(() => list.revealIndex(player.playlistPos));
    }
    width: 360
    color: Theme.overlaySurface
    radius: Theme.cornerRadiusL
    border.width: 1
    border.color: Theme.outlineMedium
    clip: true

    Column {
        anchors.fill: parent

        Item {
            width: parent.width
            height: 44

            StyledText {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr("Playlist (%1)", "playlist panel title with entry count").arg(player.playlistCount)
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeMedium
            }
            DActionButton {
                iconName: "clear_all"
                tooltipText: I18n.tr("Clear playlist", "playlist panel clear button tooltip")
                backgroundColor: Theme.secondaryContainer
                iconColor: Theme.onSecondaryContainer
                anchors.right: closeBtn.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                enabled: player.playlistCount > 0
                onClicked: player.playlistClear()
            }
            DActionButton {
                id: closeBtn
                iconName: "close"
                tooltipText: I18n.tr("Close", "playlist panel close button tooltip")
                buttonSize: Style.buttonHeightXS
                iconSize: Style.iconSizeSmall
                iconColor: Style.onSurfaceVariant
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                onClicked: panel.closeRequested()
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.outlineVariant
            opacity: 0.4
        }

        DListView {
            id: list
            width: parent.width
            height: parent.height - 45
            clip: true
            model: player.playlist
            currentIndex: player.playlistPos

            // Keep the playing entry in view: playlistPos changes come from
            // playback itself (next/previous, natural advancement), not from
            // list interaction, so following them never fights the user.
            Connections {
                target: panel.player
                function onPlaylistPosChanged() {
                    list.revealIndex(panel.player.playlistPos);
                }
            }

            delegate: Item {
                id: entry
                required property var modelData
                required property int index

                width: list.width
                height: 28

                Rectangle {
                    anchors.fill: parent
                    color: entry.index === player.playlistPos ? Theme.withAlpha(Theme.primary, 0.25)
                         : hover.containsMouse ? Theme.withAlpha(Theme.surfaceText, 0.08)
                         : "transparent"
                    radius: 6
                }

                StyledText {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: removeBtn.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: {
                        const f = entry.modelData.filename || "";
                        if (f) {
                            let base = f.split("/").pop();
                            if (f.indexOf("://") !== -1)
                                base = base.split("?")[0].split("#")[0];
                            base = decodeURIComponent(base);
                            if (base)
                                return base;
                        }
                        return entry.modelData.title || "";
                    }
                    color: entry.index === player.playlistPos ? Theme.surfaceText : Theme.surfaceTextMedium
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideMiddle
                }

                DIconButton {
                    id: removeBtn
                    iconName: "remove"
                    size: "s"
                    tooltipText: I18n.tr("Remove from playlist", "playlist entry remove button tooltip")
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: player.playlistRemove(entry.index)
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    anchors.rightMargin: 36
                    hoverEnabled: true
                    onClicked: player.playlistPlayIndex(entry.index)
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: player.playlistCount === 0
                text: I18n.tr("Empty", "empty playlist")
                color: Theme.surfaceVariantText
            }
        }
    }
}
