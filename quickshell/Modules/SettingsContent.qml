pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.DCommon.Settings as DQS

Item {
    id: root

    property int currentIndex: 0
    property var hostWindow: null
    property string searchQuery: ""
    property var results: []
    property var matchCounts: []

    readonly property bool searching: searchQuery.trim() !== ""
    readonly property var pageComponents: [generalPage, playbackPage, keyboardPage, appearancePage, subtitlesPage, aboutPage]
    readonly property var pageLabels: [I18n.tr("General", "settings sidebar tab label"), I18n.tr("Playback", "settings sidebar tab label"), I18n.tr("Keyboard", "settings sidebar tab label"), I18n.tr("Appearance", "settings sidebar tab label"), I18n.tr("Subtitles", "settings sidebar tab label"), I18n.tr("About", "settings sidebar tab label")]

    function localeDisplayName(code) {
        const locale = I18n.presentLocales[code];
        const name = locale ? locale.nativeLanguageName : code;
        return name.charAt(0).toUpperCase() + name.slice(1);
    }

    readonly property var languageOptions: [
        {
            label: I18n.tr("System default", "language dropdown option that follows the system language"),
            value: ""
        }
    ].concat(Object.keys(I18n.presentLocales).sort().map(code => ({
                label: root.localeDisplayName(code),
                value: code
            })))
    readonly property var languageLabels: languageOptions.map(option => option.label)
    readonly property var languageValues: languageOptions.map(option => option.value)

    signal resultPicked(int page, var row)

    function collectRows(item, out, state) {
        for (const child of item.children) {
            if (!child)
                continue;
            if (child.isSettingsCard === true) {
                state = Object.assign({}, state, {
                    "section": child.title || state.section
                });
            }
            if (child.isSettingsRow === true && child.title !== "") {
                out.push({
                    "row": child,
                    "section": state.section
                });
                continue;
            }
            collectRows(child, out, state);
        }
        return out;
    }

    function rebuildResults() {
        if (!searching) {
            results = [];
            matchCounts = [];
            return;
        }
        const found = [];
        const counts = [];
        for (let page = 0; page < pages.count; page++) {
            counts.push(0);
            const item = pages.itemAt(page)?.item;
            if (!item)
                continue;
            for (const hit of collectRows(item, [], {
                "section": ""
            })) {
                const score = SettingsSearch.score(searchQuery, hit.row.title, hit.row.subtitle, hit.row.keywords);
                if (score <= 0)
                    continue;
                counts[page]++;
                found.push({
                    "page": page,
                    "order": found.length,
                    "score": score,
                    "title": hit.row.title,
                    "where": [pageLabels[page], hit.section].filter(part => part !== "").join(" · "),
                    "row": hit.row
                });
            }
        }
        found.sort((a, b) => b.score - a.score || a.order - b.order);
        results = found;
        matchCounts = counts;
    }

    function pickFirst() {
        if (results.length === 0)
            return;
        resultPicked(results[0].page, results[0].row);
    }

    function revealRow(row) {
        revealTimer.row = row;
        revealTimer.restart();
    }

    function scrollToRow(row) {
        if (!row)
            return;
        let page = row.parent;
        while (page && page.isSettingsPage !== true)
            page = page.parent;
        if (!page)
            return;
        page.revealRow(row);
        if (row.flash)
            row.flash();
    }

    onSearchQueryChanged: rebuild.restart()

    Timer {
        id: rebuild

        interval: 0
        onTriggered: root.rebuildResults()
    }

    Timer {
        id: revealTimer

        property var row: null

        interval: 0
        onTriggered: {
            if (row)
                root.scrollToRow(row);
            row = null;
        }
    }

    Item {
        id: pageHeader

        width: Math.min(SettingsMetrics.contentMaxWidth, parent.width)
        anchors.horizontalCenter: parent.horizontalCenter
        height: Math.max(SettingsMetrics.pageHeaderHeight, pageHeading.implicitHeight + Theme.spacingM * 2)

        StyledText {
            id: pageHeading
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignLeft
            text: root.searching ? I18n.tr("Search results", "settings page header while a search query is typed") : root.pageLabels[root.currentIndex]
            font.pixelSize: Theme.fontSizeXXLarge
            color: Theme.surfaceText
        }
    }

    Item {
        id: pagesHost

        anchors.top: pageHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true

        Repeater {
            id: pages

            model: root.pageComponents.length

            Loader {
                id: pageLoader

                required property int index
                readonly property bool current: root.currentIndex === index

                width: pagesHost.width
                height: pagesHost.height
                y: current ? 0 : pagesHost.height
                active: current || root.searching
                enabled: current && !root.searching
                visible: !(current && root.searching)
                sourceComponent: root.pageComponents[index]
                onLoaded: rebuild.restart()
            }
        }
    }

    Rectangle {
        anchors.fill: pagesHost
        visible: root.searching
        color: "transparent"

        DQS.SettingsPage {
            StyledText {
                visible: root.results.length === 0
                width: parent.width
                text: I18n.tr("No results", "search results header when nothing matched")
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceVariantText
                horizontalAlignment: Text.AlignLeft
            }

            DQS.SettingsGroup {
                Repeater {
                    model: root.results

                    DQS.SettingsRow {
                        required property var modelData

                        clickable: true
                        showChevron: true
                        title: modelData.title
                        subtitle: modelData.where
                        onClicked: root.resultPicked(modelData.page, modelData.row)
                    }
                }
            }
        }
    }

    Component {
        id: generalPage

        DQS.SettingsPage {
            DQS.SettingsCard {
                title: I18n.tr("Interface", "settings interface card title")

                DQS.SettingsDropdownRow {
                    settingKey: "language"
                    iconName: "translate"
                    text: I18n.tr("Language", "interface language setting label")
                    keywords: I18n.tr("locale translation interface", "settings search keywords, space separated, add synonyms in your language")
                    options: root.languageLabels
                    optionValues: root.languageValues
                    currentValue: SettingsData.language
                    emptyText: I18n.tr("System default", "language dropdown option that follows the system language")
                    enableFuzzySearch: true
                    onValueChanged: value => SettingsData.language = value
                }
            }

            DQS.SettingsCard {
                title: I18n.tr("Window", "settings window card title")

                DQS.SettingsToggleRow {
                    settingKey: "resizeWindowToVideo"
                    iconName: "fit_screen"
                    text: I18n.tr("Resize window to video", "settings autofit row")
                    keywords: I18n.tr("aspect ratio fit size dimensions", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Automatically fit the window to the video's aspect ratio when playback starts and enable the fit button. This only works when the dvideo window is floating; tiled windows are sized by the window manager.", "settings autofit description")
                    checked: SettingsData.resizeWindowToVideo
                    onToggled: checked => SettingsData.resizeWindowToVideo = checked
                }

                DQS.SettingsToggleRow {
                    settingKey: "controlsAutoHide"
                    iconName: "visibility_off"
                    text: I18n.tr("Auto-hide controls", "settings autohide row")
                    keywords: I18n.tr("fade interface overlay buttons mouse", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Fade out the controls during playback. Move the mouse to bring them back.", "settings autohide description")
                    checked: SettingsData.controlsAutoHide
                    onToggled: checked => SettingsData.controlsAutoHide = checked
                }

                DQS.SettingsSliderRow {
                    settingKey: "controlsHideDelay"
                    iconName: "timer"
                    text: I18n.tr("Controls hide delay", "settings hide delay row")
                    keywords: I18n.tr("fade timeout seconds overlay disappear autohide", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("How long the controls stay visible during playback before fading out.", "settings hide delay description")
                    minimum: 1
                    maximum: 10
                    unit: "s"
                    enabled: SettingsData.controlsAutoHide
                    value: SettingsData.controlsHideDelay
                    onSliderValueChanged: newValue => SettingsData.controlsHideDelay = newValue
                }
            }
        }
    }

    Component {
        id: playbackPage

        DQS.SettingsPage {
            DQS.SettingsCard {
                DQS.SettingsToggleRow {
                    settingKey: "rememberVolume"
                    iconName: "volume_up"
                    text: I18n.tr("Remember volume", "settings remember volume row")
                    keywords: I18n.tr("audio level restore startup", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Restore the last volume when the player starts.", "settings remember volume description")
                    checked: SettingsData.rememberVolume
                    onToggled: checked => SettingsData.rememberVolume = checked
                }

                DQS.SettingsSliderRow {
                    settingKey: "volumeStep"
                    iconName: "equalizer"
                    text: I18n.tr("Volume step", "settings volume step row")
                    keywords: I18n.tr("audio scroll wheel increment percent", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Volume change per scroll step.", "settings volume step description")
                    value: SettingsData.volumeStep
                    minimum: 1
                    maximum: 20
                    unit: "%"
                    onSliderValueChanged: newValue => SettingsData.volumeStep = newValue
                }

                DQS.SettingsSliderRow {
                    settingKey: "seekStep"
                    iconName: "forward_media"
                    text: I18n.tr("Seek step", "settings seek step row")
                    keywords: I18n.tr("skip jump arrow keys seconds rewind forward", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Seconds to skip with the left and right arrow keys.", "settings seek step description")
                    value: SettingsData.seekStep
                    minimum: 1
                    maximum: 30
                    unit: "s"
                    onSliderValueChanged: newValue => SettingsData.seekStep = newValue
                }

                DQS.SettingsDropdownRow {
                    settingKey: "openBehavior"
                    iconName: "playlist_add"
                    text: I18n.tr("Opening files while playing", "settings open behavior row")
                    keywords: I18n.tr("playlist queue append replace double click file manager", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("What happens when you open new files while something is already playing.", "settings open behavior description")
                    options: [I18n.tr("Add to playlist", "settings open behavior append option"), I18n.tr("Replace playlist", "settings open behavior replace option")]
                    optionValues: ["append", "replace"]
                    currentValue: SettingsData.openBehavior
                    onValueChanged: value => SettingsData.openBehavior = value
                }
            }
        }
    }

    Component {
        id: keyboardPage

        SettingsKeyboardPage {
        }
    }

    Component {
        id: appearancePage

        DQS.SettingsPage {
            DQS.SettingsCard {
                title: I18n.tr("Theme", "settings theme card title")

                DQS.SettingsButtonGroupRow {
                    settingKey: "themeMode"
                    iconName: "contrast"
                    text: I18n.tr("Theme", "settings theme row")
                    keywords: I18n.tr("dark light color scheme mode", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Color scheme the player follows.", "settings theme description")
                    model: [I18n.tr("System", "settings theme system option"), I18n.tr("Light", "settings theme light option"), I18n.tr("Dark", "settings theme dark option")]
                    values: ["auto", "light", "dark"]
                    value: SettingsData.themeMode
                    onValueSelected: value => SettingsData.themeMode = value
                }
            }

            DQS.SettingsCard {
                title: I18n.tr("On-screen display", "settings osd card title")

                DQS.SettingsToggleRow {
                    settingKey: "osdEnabled"
                    iconName: "smart_display"
                    text: I18n.tr("On-screen display", "settings osd row")
                    keywords: I18n.tr("osd overlay messages volume feedback", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Show brief playback feedback messages over the video.", "settings osd description")
                    checked: SettingsData.osdEnabled
                    onToggled: checked => SettingsData.osdEnabled = checked
                }

                DQS.SettingsDropdownRow {
                    settingKey: "osdPosition"
                    iconName: "vertical_align_top"
                    text: I18n.tr("OSD position", "settings osd position row")
                    keywords: I18n.tr("osd top bottom overlay placement", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Where on-screen messages appear.", "settings osd position description")
                    options: [I18n.tr("Top", "settings osd position top option"), I18n.tr("Bottom", "settings osd position bottom option")]
                    optionValues: ["top", "bottom"]
                    currentValue: SettingsData.osdPosition
                    onValueChanged: value => SettingsData.osdPosition = value
                }
            }
        }
    }

    Component {
        id: subtitlesPage

        DQS.SettingsPage {
            DQS.SettingsCard {
                DQS.SettingsToggleRow {
                    settingKey: "autoShowSubtitles"
                    iconName: "subtitles"
                    text: I18n.tr("Show subtitles automatically", "settings auto subtitles row")
                    keywords: I18n.tr("subtitles automatic first track captions enable", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Select the first subtitle track when a file starts playing.", "settings auto subtitles description")
                    checked: SettingsData.autoShowSubtitles
                    onToggled: checked => SettingsData.autoShowSubtitles = checked
                }

                DQS.SettingsSliderRow {
                    settingKey: "subtitleFontSize"
                    iconName: "text_fields"
                    text: I18n.tr("Subtitle font size", "settings subtitle font size row")
                    keywords: I18n.tr("subtitles text size captions scale", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Text size of the subtitle overlay.", "settings subtitle font size description")
                    value: SettingsData.subtitleFontSize
                    minimum: 12
                    maximum: 48
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.subtitleFontSize = newValue
                }

                DQS.SettingsSliderRow {
                    settingKey: "subtitleBottomMargin"
                    iconName: "vertical_align_bottom"
                    text: I18n.tr("Subtitle position", "settings subtitle position row")
                    keywords: I18n.tr("subtitles bottom margin vertical offset captions", "settings search keywords, space separated, add synonyms in your language")
                    description: I18n.tr("Distance from the bottom edge of the window.", "settings subtitle position description")
                    value: SettingsData.subtitleBottomMargin
                    minimum: 30
                    maximum: 200
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.subtitleBottomMargin = newValue
                }
            }
        }
    }

    Component {
        id: aboutPage

        SettingsAboutPage {
        }
    }
}
