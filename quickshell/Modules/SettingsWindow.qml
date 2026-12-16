pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modules
import qs.DCommon.Widgets

FloatingWindow {
    id: settingsWindow

    property int currentTabIndex: 0
    property bool isCompactMode: width < SettingsMetrics.compactBreakpoint
    property bool menuVisible: false
    readonly property bool compactSearch: isCompactMode && menuVisible && content.searching

    function show() {
        visible = true;
    }

    function hide() {
        visible = false;
        sidebar.clearSearch();
    }

    function reveal(page, row) {
        currentTabIndex = page;
        sidebar.clearSearch();
        if (isCompactMode)
            menuVisible = false;
        content.revealRow(row);
    }

    onClosed: hide()

    title: I18n.tr("Dux Video Settings", "settings window title")
    minimumSize: Qt.size(SettingsMetrics.windowMinWidth, SettingsMetrics.windowMinHeight)
    implicitWidth: screen ? Math.min(SettingsMetrics.windowWidth, screen.width - Theme.spacingXL * 2) : SettingsMetrics.windowWidth
    implicitHeight: screen ? Math.min(SettingsMetrics.windowHeight, screen.height - Theme.spacingXL * 2) : SettingsMetrics.windowHeight
    color: Theme.windowSurface
    surfaceFormat.opaque: false
    visible: false

    onIsCompactModeChanged: menuVisible = false

    FocusScope {
        anchors.fill: parent
        focus: true

        readonly property bool isFloatingWindowSurface: true
        readonly property color surfaceColor: settingsWindow.color

        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                if (!sidebar.clearSearch() && !sidebar.clearHighlight())
                    settingsWindow.hide();
                event.accepted = true;
                return;
            }
            if (contentScope.activeFocus || !sidebar.visible)
                return;
            switch (event.key) {
            case Qt.Key_Down:
            case Qt.Key_J:
                sidebar.moveHighlight(1);
                break;
            case Qt.Key_Up:
            case Qt.Key_K:
                sidebar.moveHighlight(-1);
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
                if (!sidebar.selectHighlighted())
                    return;
                break;
            default:
                return;
            }
            event.accepted = true;
        }

        Column {
            anchors.fill: parent
            spacing: 0

            DWindowHeader {
                id: header
                width: parent.width
                z: 10
                controls: windowControls
                title: I18n.tr("Settings", "settings window header title")
                closeTooltipText: I18n.tr("Close", "window close button tooltip")
                onCloseRequested: settingsWindow.hide()

                DActionButton {
                    visible: settingsWindow.isCompactMode
                    iconName: "menu"
                    buttonSize: Theme.buttonHeightXXS
                    tooltipText: I18n.tr("Menu", "settings header button that shows the section list on narrow windows")
                    Accessible.name: I18n.tr("Menu", "settings header button that shows the section list on narrow windows")
                    onClicked: settingsWindow.menuVisible = !settingsWindow.menuVisible
                }
            }

            Item {
                width: parent.width
                height: parent.height - header.height
                clip: true

                SettingsSidebar {
                    id: sidebar
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: settingsWindow.compactSearch ? undefined : parent.bottom
                    height: settingsWindow.compactSearch ? implicitHeight : undefined
                    width: settingsWindow.isCompactMode ? parent.width : implicitWidth
                    visible: settingsWindow.isCompactMode ? settingsWindow.menuVisible : true
                    fieldOnly: settingsWindow.compactSearch
                    currentIndex: settingsWindow.currentTabIndex
                    matchCounts: content.matchCounts
                    onTabSelected: index => {
                        settingsWindow.currentTabIndex = index;
                        sidebar.clearSearch();
                        if (settingsWindow.isCompactMode)
                            settingsWindow.menuVisible = false;
                    }
                    onSearchAccepted: content.pickFirst()
                }

                FocusScope {
                    id: contentScope

                    readonly property real paneInset: SettingsMetrics.paneMargin

                    anchors.left: settingsWindow.isCompactMode ? (settingsWindow.menuVisible && !settingsWindow.compactSearch ? sidebar.right : parent.left) : sidebar.right
                    anchors.right: parent.right
                    anchors.top: settingsWindow.compactSearch ? sidebar.bottom : parent.top
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: settingsWindow.isCompactMode ? paneInset : 0
                    anchors.rightMargin: paneInset
                    anchors.bottomMargin: paneInset

                    Rectangle {
                        anchors.fill: parent
                        radius: SettingsMetrics.paneRadius
                        color: SettingsMetrics.paneColor
                    }

                    SettingsContent {
                        id: content

                        anchors.fill: parent
                        anchors.leftMargin: SettingsMetrics.panePadding
                        anchors.rightMargin: SettingsMetrics.panePadding
                        currentIndex: settingsWindow.currentTabIndex
                        hostWindow: settingsWindow
                        searchQuery: sidebar.query
                        onResultPicked: (page, row) => settingsWindow.reveal(page, row)
                    }
                }
            }
        }
    }

    FloatingWindowControls {
        id: windowControls
        targetWindow: settingsWindow
    }
}
