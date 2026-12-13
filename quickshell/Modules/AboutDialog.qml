import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Services

DDialog {
    id: root

    readonly property string versionText: DuxPlayerService.daemonVersion !== "" ? DuxPlayerService.daemonVersion : I18n.tr("unknown", "about dialog version fallback")

    embedded: false
    opened: false
    title: I18n.tr("About Dux Player", "about dialog title")
    maximumWidth: 480
    onAccepted: opened = false
    onRejected: opened = false

    Row {
        width: parent.width
        spacing: Theme.spacingM

        DSVGIcon {
            source: Qt.resolvedUrl("../assets/icon.svg")
            size: 48
            width: size
            height: size
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            width: parent.width - 48 - parent.spacing
            spacing: Theme.spacingXS
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                width: parent.width
                text: "Dux Player"
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeXLarge
                font.weight: Theme.fontWeightMedium
            }

            StyledText {
                width: parent.width
                text: I18n.tr("Version", "about dialog version label") + " " + root.versionText
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }
        }
    }

    StyledText {
        width: parent.width
        text: I18n.tr("A lightweight audio and video player built on mpv with a Quickshell interface.", "about dialog description")
        color: Theme.surfaceText
        font.pixelSize: Theme.fontSizeMedium
        wrapMode: Text.Wrap
    }

    StyledText {
        width: parent.width
        text: I18n.tr("Copyright © 2026 dplayer contributors", "about dialog copyright notice")
        color: Theme.surfaceVariantText
        font.pixelSize: Theme.fontSizeSmall
    }

    StyledText {
        width: parent.width
        text: I18n.tr("Licensed under the MIT License. Bundled runtime and media components retain their own licenses.", "about dialog license summary")
        color: Theme.surfaceVariantText
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.Wrap
    }

    actions: [
        DButton {
            text: I18n.tr("Project page", "about dialog project page button")
            variant: "text"
            iconName: "open_in_new"
            onClicked: Qt.openUrlExternally("https://github.com/frontyard/dplayer")
        },
        DButton {
            text: I18n.tr("Close", "about dialog close button")
            onClicked: root.rejected()
        }
    ]
}
