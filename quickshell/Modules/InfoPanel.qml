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
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true
    width: 360
    color: Theme.overlaySurface
    radius: Theme.cornerRadiusL
    border.width: 1
    border.color: Theme.outlineMedium
    clip: true

    // rows: [{section} | {label, value}]
    property var rows: []

    function fmtBytes(bytes) {
        if (!bytes || bytes <= 0)
            return "";
        const mib = bytes / 1048576;
        if (mib >= 1024)
            return I18n.tr("%1 GiB", "file size in gibibytes").arg((mib / 1024).toFixed(2));
        return I18n.tr("%1 MiB", "file size in mebibytes").arg(mib.toFixed(1));
    }

    function fmtBitrate(bits) {
        if (!bits || bits <= 0)
            return "";
        if (bits >= 1e6)
            return I18n.tr("%1 Mb/s", "bitrate in megabits per second").arg((bits / 1e6).toFixed(1));
        return I18n.tr("%1 kb/s", "bitrate in kilobits per second").arg(Math.round(bits / 1e3));
    }

    function text(value) {
        if (value === undefined || value === null)
            return "";
        return String(value).trim();
    }

    function pushRow(rows, label, value, elide) {
        const s = text(value);
        if (!s)
            return;
        rows.push({ label: label, value: s, elide: elide === true });
    }

    function fmtNumber(value, decimals) {
        const n = Number(value);
        if (!isFinite(n))
            return "";
        let out = n.toFixed(decimals === undefined ? 3 : decimals);
        if (out.indexOf(".") >= 0)
            out = out.replace(/0+$/, "").replace(/\.$/, "");
        return out;
    }

    function fmtFps(value) {
        const n = Number(value);
        if (!isFinite(n) || n <= 0)
            return "";
        return I18n.tr("%1 fps", "video framerate").arg(fmtNumber(n, 3));
    }

    function fmtSampleRate(rate) {
        const n = Number(rate);
        if (!isFinite(n) || n <= 0)
            return "";
        return I18n.tr("%1 kHz", "audio sample rate").arg((n / 1000).toFixed(1));
    }

    function mapValue(map, name) {
        if (!map)
            return "";
        const wanted = name.toLowerCase();
        for (const key in map) {
            if (String(key).toLowerCase() === wanted)
                return text(map[key]);
        }
        return "";
    }

    function metadataValue(filtered, raw, name) {
        return mapValue(filtered, name) || mapValue(raw, name);
    }

    function asList(value) {
        return value && value.length !== undefined ? value : [];
    }

    function selectedTrack(tracks, type) {
        let first = null;
        for (let i = 0; i < tracks.length; i++) {
            const track = tracks[i];
            if (!track || track.type !== type)
                continue;
            if (!first)
                first = track;
            if (track.selected === true)
                return track;
        }
        return first;
    }

    function trackTypeLabel(type, ordinal) {
        switch (type) {
        case "audio":
            return I18n.tr("Audio %1", "numbered audio track label").arg(ordinal + 1);
        case "sub":
            return I18n.tr("Subtitle %1", "numbered subtitle track label").arg(ordinal + 1);
        default:
            return I18n.tr("Video %1", "numbered video track label").arg(ordinal + 1);
        }
    }

    function trackLanguage(track) {
        return text(track.lang) || mapValue(track.metadata, "language");
    }

    function trackSummary(track) {
        const parts = [];
        const add = value => {
            const s = text(value);
            if (s)
                parts.push(s);
        };

        const title = text(track.title) || mapValue(track.metadata, "title");
        const lang = trackLanguage(track);
        if (title !== "" && lang !== "")
            add(I18n.tr("%1 (%2)", "track label with title then language code").arg(title).arg(lang));
        else
            add(title || lang);
        add(track.codec || track.decoder);
        add(track["codec-profile"]);
        switch (track.type) {
        case "video":
            if (track["demux-w"] && track["demux-h"])
                add(I18n.tr("%1 × %2", "video resolution width then height").arg(track["demux-w"]).arg(track["demux-h"]));
            add(fmtFps(track["demux-fps"]));
            break;
        case "audio":
            add(track["demux-channels"] || track["demux-channel-count"]);
            add(fmtSampleRate(track["demux-samplerate"]));
            break;
        }

        const flags = [];
        if (track.default === true)
            flags.push(I18n.tr("default", "track flag shown in media information"));
        if (track.forced === true)
            flags.push(I18n.tr("forced", "track flag shown in media information"));
        if (track.external === true)
            flags.push(I18n.tr("external", "track flag shown in media information"));
        if (track["hearing-impaired"] === true)
            flags.push(I18n.tr("hearing impaired", "accessibility track flag shown in media information"));
        if (track["visual-impaired"] === true)
            flags.push(I18n.tr("visually impaired", "accessibility track flag shown in media information"));
        if (flags.length)
            add(flags.join(", "));
        return parts.join(" · ");
    }

    function appendMetadata(rows, fileName) {
        const filtered = player.getMpvProperty("filtered-metadata") || {};
        const raw = player.getMpvProperty("metadata") || player.metadata || {};
        const metadataRows = [];
        const add = (label, name, elide) => pushRow(metadataRows, label, metadataValue(filtered, raw, name), elide);
        const title = metadataValue(filtered, raw, "title");
        if (title && title !== fileName)
            pushRow(metadataRows, I18n.tr("Title", "media information metadata title row"), title, true);
        add(I18n.tr("Artist", "media information metadata artist row"), "artist", true);
        add(I18n.tr("Album", "media information metadata album row"), "album", true);
        add(I18n.tr("Date", "media information metadata date row"), "date");
        add(I18n.tr("Genre", "media information metadata genre row"), "genre");
        add(I18n.tr("Comment", "media information metadata comment row"), "comment", true);
        add(I18n.tr("Encoder", "media information metadata encoder row"), "encoder", true);
        if (!metadataRows.length)
            return;
        rows.push({ section: I18n.tr("Metadata", "media information metadata section") });
        for (let i = 0; i < metadataRows.length; i++)
            rows.push(metadataRows[i]);
    }

    function appendTracks(rows, tracks) {
        if (!tracks.length)
            return;
        rows.push({ section: I18n.tr("Tracks", "media information tracks section") });
        const ordinals = { video: 0, audio: 0, sub: 0 };
        for (let i = 0; i < tracks.length; i++) {
            const track = tracks[i];
            const type = track && track.type ? track.type : "";
            if (ordinals[type] === undefined)
                continue;
            const ordinal = ordinals[type]++;
            pushRow(rows, trackTypeLabel(type, ordinal), trackSummary(track), true);
        }
    }

    function appendChapters(rows) {
        const chapters = asList(player.getMpvProperty("chapter-list"));
        if (!chapters.length)
            return;
        rows.push({ section: I18n.tr("Chapters", "media information chapters section") });
        const currentValue = player.getMpvProperty("chapter");
        const current = currentValue === undefined || currentValue === null ? NaN : Number(currentValue);
        if (!isFinite(current) || current < 0 || current >= chapters.length) {
            pushRow(rows, I18n.tr("Count", "media information chapter count row"), chapters.length);
            return;
        }
        const index = Math.floor(current);
        const chapter = chapters[index];
        const title = chapter ? text(chapter.title) : "";
        let value = (index + 1) + " / " + chapters.length;
        if (title)
            value += " — " + title;
        pushRow(rows, I18n.tr("Current", "media information current chapter row"), value, true);
    }

    // File size comes from the daemon's files service (async) since the
    // player itself does not know it.
    property string fileSize: ""

    function refreshFileSize() {
        fileSize = "";
        const path = player.path;
        if (!path.startsWith("file://"))
            return;
        FilesService.stat(decodeURIComponent(path.substring(7)), result => {
            if (result && result.entry && result.entry.size > 0)
                fileSize = fmtBytes(result.entry.size);
        });
    }

    onOpenChanged: {
        if (open) {
            refreshFileSize();
            collect();
        }
    }

    function collect() {
        const rows = [];
        const path = player.path || "";
        const fileName = (decodeURIComponent(path).split("/").pop() || player.mediaTitle || "");
        const tracks = asList(player.getMpvProperty("track-list"));
        const videoTrack = selectedTrack(tracks, "video");
        const audioTrack = selectedTrack(tracks, "audio");

        rows.push({ section: I18n.tr("File", "media information file section") });
        rows.push({ label: I18n.tr("Name", "media information file name row"), value: fileName });
        const format = player.getMpvProperty("file-format") || "";
        if (format)
            rows.push({ label: I18n.tr("Format", "media information container format row"), value: format });
        if (fileSize)
            rows.push({ label: I18n.tr("Size", "media information file size row"), value: fileSize });
        rows.push({ label: I18n.tr("Duration", "media information duration row"), value: fmtTime(player.duration) });
        rows.push({ label: I18n.tr("Path", "media information file path row"), value: decodeURIComponent(path), elide: true });

        appendMetadata(rows, fileName);

        const v = player.videoParams;
        if (v && v.w) {
            rows.push({ section: I18n.tr("Video", "media information video section") });
            rows.push({ label: I18n.tr("Codec", "media information codec row"), value: player.getMpvProperty("video-codec") || "" });
            if (videoTrack && videoTrack["codec-profile"])
                rows.push({ label: I18n.tr("Profile", "media information codec profile row"), value: videoTrack["codec-profile"] });
            rows.push({ label: I18n.tr("Resolution", "media information resolution row"), value: I18n.tr("%1 × %2", "video resolution width then height").arg(v.w).arg(v.h) });
            const aspectNumber = Number(v.aspect);
            const aspect = text(v["aspect-name"]) || (isFinite(aspectNumber) && aspectNumber > 0 ? fmtNumber(aspectNumber, 3) : "");
            if (aspect)
                rows.push({ label: I18n.tr("Aspect ratio", "media information aspect ratio row"), value: aspect });
            const fps = fmtFps(v.fps || player.getMpvProperty("container-fps") || player.getMpvProperty("estimated-vf-fps"));
            if (fps)
                rows.push({ label: I18n.tr("Framerate", "media information framerate row"), value: fps });
            let pixel = v["hw-pixelformat"] || v.pixelformat || "";
            if (v.pixelformat && v["hw-pixelformat"] && v["hw-pixelformat"] !== v.pixelformat)
                pixel = v["hw-pixelformat"] + " (" + v.pixelformat + ")";
            if (pixel)
                rows.push({ label: I18n.tr("Pixel format", "media information pixel format row"), value: pixel });
            pushRow(rows, I18n.tr("Color matrix", "media information color matrix row"), v.colormatrix);
            pushRow(rows, I18n.tr("Color primaries", "media information color primaries row"), v.primaries);
            pushRow(rows, I18n.tr("Color transfer", "media information color transfer row"), v.gamma);
            pushRow(rows, I18n.tr("Color range", "media information color range row"), v.colorlevels);
            pushRow(rows, I18n.tr("Chroma location", "media information chroma location row"), v["chroma-location"]);
            const par = Number(v.par);
            if (isFinite(par) && par > 0 && Math.abs(par - 1) > 0.001)
                pushRow(rows, I18n.tr("Pixel aspect ratio", "media information pixel aspect ratio row"), fmtNumber(par, 3));
            if (v["crop-w"] && v["crop-h"] && (v["crop-w"] !== v.w || v["crop-h"] !== v.h))
                pushRow(rows, I18n.tr("Crop", "media information crop size row"), I18n.tr("%1 × %2", "video resolution width then height").arg(v["crop-w"]).arg(v["crop-h"]));
            const rotation = Number(v.rotate);
            if (isFinite(rotation) && rotation !== 0)
                pushRow(rows, I18n.tr("Rotation", "media information rotation row"), String(rotation) + "°");
            const stereo = text(v["stereo-in"]);
            if (stereo && stereo !== "mono")
                pushRow(rows, I18n.tr("3D layout", "media information stereo video layout row"), stereo);
            const vbr = fmtBitrate(player.getMpvProperty("video-bitrate"));
            if (vbr)
                rows.push({ label: I18n.tr("Bitrate", "media information bitrate row"), value: vbr });
            const hw = player.hwdecCurrent || "";
            if (hw && hw !== "no")
                rows.push({ label: I18n.tr("HW decode", "media information hardware decoder row"), value: hw });
        }

        const a = player.getMpvProperty("audio-params");
        const audioCodec = player.getMpvProperty("audio-codec");
        if (a && audioCodec) {
            rows.push({ section: I18n.tr("Audio", "media information audio section") });
            rows.push({ label: I18n.tr("Codec", "media information codec row"), value: audioCodec });
            if (audioTrack && audioTrack["codec-profile"])
                rows.push({ label: I18n.tr("Profile", "media information codec profile row"), value: audioTrack["codec-profile"] });
            rows.push({ label: I18n.tr("Channels", "media information audio channels row"), value: String(a["hr-channels"] || a.channels || a["channel-count"] || "") });
            if (a.samplerate)
                rows.push({ label: I18n.tr("Sample rate", "media information sample rate row"), value: fmtSampleRate(a.samplerate) });
            pushRow(rows, I18n.tr("Sample format", "media information audio sample format row"), a.format);
            const abr = fmtBitrate(player.getMpvProperty("audio-bitrate"));
            if (abr)
                rows.push({ label: I18n.tr("Bitrate", "media information bitrate row"), value: abr });
        }

        appendTracks(rows, tracks);
        appendChapters(rows);

        rows.push({ section: I18n.tr("Playback", "media information playback section") });
        rows.push({ label: I18n.tr("Position", "media information playback position row"), value: fmtTime(player.position) });
        if (player.speed !== 1)
            rows.push({ label: I18n.tr("Speed", "media information playback speed row"), value: I18n.tr("%1×", "playback speed").arg(player.speed.toFixed(2)) });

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
                text: I18n.tr("Info", "media information panel title")
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeMedium
            }
            DActionButton {
                iconName: "close"
                tooltipText: I18n.tr("Close", "media information panel close button tooltip")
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
