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

    // rows: [{section} | {label, value}]
    property var rows: []

    function fmtBitrate(bits) {
        if (!bits || bits <= 0)
            return "";
        return bits >= 1e6 ? (bits / 1e6).toFixed(1) + " Mb/s" : Math.round(bits / 1e3) + " kb/s";
    }

    function fmtBytes(bytes) {
        if (!bytes || bytes <= 0)
            return "";
        const mib = bytes / 1048576;
        return mib >= 1024 ? (mib / 1024).toFixed(2) + " GiB" : mib.toFixed(1) + " MiB";
    }

    function collect() {
        const rows = [];
        const path = player.getMpvProperty("path") || "";
        const size = panel.fmtBytes(player.getMpvProperty("file-size"));
        const fileName = (path.split("/").pop() || player.mediaTitle || "");

        rows.push({ section: I18n.tr("File") });
        rows.push({ label: I18n.tr("Name"), value: decodeURIComponent(fileName) });
        rows.push({ label: I18n.tr("Format"), value: player.getMpvProperty("file-format") || "" });
        if (size)
            rows.push({ label: I18n.tr("Size"), value: size });
        rows.push({ label: I18n.tr("Duration"), value: fmtTime(player.duration) });
        rows.push({ label: I18n.tr("Path"), value: decodeURIComponent(path), elide: true });

        const v = player.getMpvProperty("video-params");
        if (v && v.w) {
            rows.push({ section: I18n.tr("Video") });
            rows.push({ label: I18n.tr("Codec"), value: player.getMpvProperty("video-codec") || "" });
            rows.push({ label: I18n.tr("Resolution"), value: v.w + "×" + v.h });
            if (v.fps)
                rows.push({ label: I18n.tr("Framerate"), value: v.fps.toFixed(v.fps % 1 ? 3 : 0) + " fps" });
            let pixel = v["hw-pixelformat"] || v.pixelformat || "";
            if (v.pixelformat && v["hw-pixelformat"] && v["hw-pixelformat"] !== v.pixelformat)
                pixel = v["hw-pixelformat"] + " (" + v.pixelformat + ")";
            if (pixel)
                rows.push({ label: I18n.tr("Pixel format"), value: pixel });
            const vbr = panel.fmtBitrate(player.getMpvProperty("video-bitrate"));
            if (vbr)
                rows.push({ label: I18n.tr("Bitrate"), value: vbr });
            const hw = player.hwdecCurrent || "";
            if (hw && hw !== "no")
                rows.push({ label: I18n.tr("HW decode"), value: hw });
        }

        const a = player.getMpvProperty("audio-params");
        if (a && player.getMpvProperty("audio-codec")) {
            rows.push({ section: I18n.tr("Audio") });
            rows.push({ label: I18n.tr("Codec"), value: player.getMpvProperty("audio-codec") });
            rows.push({ label: I18n.tr("Channels"), value: String(a.channels || "") });
            if (a.samplerate)
                rows.push({ label: I18n.tr("Sample rate"), value: (a.samplerate / 1000).toFixed(1) + " kHz" });
            const abr = panel.fmtBitrate(player.getMpvProperty("audio-bitrate"));
            if (abr)
                rows.push({ label: I18n.tr("Bitrate"), value: abr });
        }

        rows.push({ section: I18n.tr("Playback") });
        rows.push({ label: I18n.tr("Position"), value: fmtTime(player.position) });
        if (player.speed !== 1)
            rows.push({ label: I18n.tr("Speed"), value: player.speed.toFixed(2) + "x" });

        panel.rows = rows;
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

    onOpenChanged: { if (open) collect(); }

    Timer {
        interval: 1000
        running: panel.open
        repeat: true
        onTriggered: panel.collect()
    }

    // header
    Item {
        id: header
        anchors.top: parent.top
        width: parent.width
        height: 44

            StyledText {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr("Info")
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeMedium
            }
            DActionButton {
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
        id: divider
        anchors.top: header.bottom
        width: parent.width
        height: 1
        color: Theme.outlineVariant
        opacity: 0.4
    }

    Flickable {
        anchors.top: divider.bottom
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        contentWidth: width
        contentHeight: statsColumn.implicitHeight

        Column {
            id: statsColumn
            width: parent.width
            topPadding: 8
            bottomPadding: 10
            leftPadding: 14
            rightPadding: 14
            spacing: 4

            Repeater {
                model: panel.rows

                delegate: Item {
                    required property var modelData

                    width: parent ? parent.width : 0
                    height: modelData.section ? 26 : 18

                    StyledText {
                        anchors.fill: parent
                        visible: !!modelData.section
                        text: modelData.section || ""
                        color: Theme.primary
                        font.pixelSize: Theme.fontSizeXSmall
                        font.weight: Font.DemiBold
                        verticalAlignment: Text.AlignVCenter
                    }

                    Row {
                        anchors.fill: parent
                        visible: !modelData.section
                        spacing: 8

                        StyledText {
                            width: 92
                            text: modelData.label || ""
                            color: Theme.surfaceVariantText
                            font.pixelSize: Theme.fontSizeXSmall
                            elide: Text.ElideRight
                        }
                        StyledText {
                            width: parent.width - 100
                            text: modelData.value || ""
                            color: Theme.surfaceText
                            font.pixelSize: Theme.fontSizeXSmall
                            elide: modelData.elide ? Text.ElideMiddle : Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
