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
    width: 360
    color: Theme.overlaySurface
    radius: Theme.cornerRadiusL
    border.width: 1
    border.color: Theme.outlineMedium
    clip: true

    Column {
        anchors.fill: parent

        // header
        Item {
            width: parent.width
            height: 44

            StyledText {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr("Playlist") + " (" + player.playlistCount + ")"
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeMedium
            }
            DActionButton {
                iconName: "clear_all"
                tooltipText: "Clear playlist"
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
                tooltipText: "Close"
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

        ListView {
            id: list
            width: parent.width
            height: parent.height - 45
            clip: true
            model: player.playlist
            currentIndex: player.playlistPos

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
