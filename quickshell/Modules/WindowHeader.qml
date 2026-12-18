import QtQuick
import qs.DCommon.Common
import qs.DCommon.Widgets

Item {
    id: root

    required property var controls
    property string title: ""
    property real titleFontSize: Style.fontSizeLarge
    property int titleWeight: Style.fontWeightMedium
    property int titleAlignment: Text.AlignHCenter
    property bool wrapTitle: false
    property real horizontalPadding: -1
    property real verticalPadding: Style.windowInset
    property bool showDivider: false // !TODO: plugin compat, the header no longer draws a divider
    property string subtitle: ""
    property string iconName: "" // !TODO: plugin compat, the header no longer draws an icon
    property bool closeEnabled: true
    property string closeTooltipText: ""
    property color actionBackgroundColor: "transparent"
    property bool showExtraActions: true
    default property alias actions: extraActions.data

    readonly property bool compositorDecorated: controls !== null && !Host.ownWindowDecorations
    readonly property bool hasActions: showExtraActions && extraActions.implicitWidth > 0
    readonly property bool collapsed: compositorDecorated && !hasActions
    readonly property bool centered: titleAlignment === Text.AlignHCenter
    readonly property real edgeInset: horizontalPadding >= 0 ? horizontalPadding : Style.windowInset
    readonly property real titleGap: horizontalPadding >= 0 ? horizontalPadding : Style.spacingM
    readonly property real buttonsReserve: buttons.width + edgeInset + titleGap

    signal closeRequested

    function relayoutActions() {
        extraActions.forceLayout();
        buttons.forceLayout();
    }

    function queueActionsLayout() {
        Qt.callLater(relayoutActions);
    }

    implicitHeight: collapsed ? verticalPadding : Math.max(buttons.implicitHeight, titleColumn.implicitHeight) + verticalPadding * 2
    height: implicitHeight
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    component WindowButton: DActionButton {
        anchors.verticalCenter: parent.verticalCenter
        buttonSize: Style.buttonHeightXS
        iconSize: Style.iconSizeSmall
        iconColor: Style.onSurfaceVariant
    }

    MouseArea {
        anchors.left: parent.left
        anchors.right: buttons.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.rightMargin: Style.spacingM
        enabled: root.controls !== null && !root.compositorDecorated
        onPressed: root.controls.tryStartMove()
        onDoubleClicked: root.controls.tryToggleMaximize()
    }

    Column {
        id: titleColumn
        width: root.centered ? Math.max(0, root.width - 2 * Math.max(root.edgeInset, root.buttonsReserve)) : Math.max(0, root.width - root.edgeInset - root.buttonsReserve)
        x: root.centered ? (root.width - width) / 2 : (LayoutMirroring.enabled ? root.buttonsReserve : root.edgeInset)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacingXS
        visible: !root.compositorDecorated

        StyledText {
            width: parent.width
            text: root.title
            font.pixelSize: root.titleFontSize
            font.weight: root.titleWeight
            color: Style.surfaceText
            horizontalAlignment: root.titleAlignment
            elide: root.wrapTitle ? Text.ElideNone : Text.ElideRight
            wrapMode: root.wrapTitle ? Text.Wrap : Text.NoWrap
        }

        StyledText {
            width: parent.width
            text: root.subtitle
            font.pixelSize: Style.fontSizeSmall
            color: Style.surfaceTextMedium
            horizontalAlignment: root.titleAlignment
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            visible: text !== ""
        }
    }

    Row {
        id: buttons
        anchors.right: parent.right
        anchors.rightMargin: root.edgeInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.windowInset

        WindowButton {
            objectName: "minimizeWindow"
            visible: !root.compositorDecorated && (root.controls?.canMinimize ?? false)
            iconName: "minimize"
            tooltipText: I18n.tr("Minimize", "window minimize button tooltip")
            Accessible.name: I18n.tr("Minimize", "window minimize button tooltip")
            onClicked: root.controls.tryMinimize()
        }

        Row {
            id: extraActions
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.windowInset
            visible: root.showExtraActions
            onVisibleChanged: root.queueActionsLayout()
        }

        WindowButton {
            objectName: "maximizeWindow"
            visible: !root.compositorDecorated && (root.controls?.canMaximize ?? false)
            backgroundColor: root.actionBackgroundColor
            iconName: root.controls?.targetWindow?.fullscreen ? "fullscreen_exit" : "fullscreen"
            tooltipText: root.controls?.targetWindow?.fullscreen ? I18n.tr("Exit fullscreen", "window fullscreen button tooltip") : I18n.tr("Fullscreen", "window fullscreen button tooltip")
            Accessible.name: root.controls?.targetWindow?.fullscreen ? I18n.tr("Exit fullscreen", "window fullscreen button tooltip") : I18n.tr("Fullscreen", "window fullscreen button tooltip")
            onClicked: root.controls.tryToggleMaximize()
        }

        WindowButton {
            objectName: "closeWindow"
            visible: !root.compositorDecorated
            enabled: root.closeEnabled
            buttonSize: Style.buttonHeightXS + Style.spacingXS
            iconName: "close"
            backgroundColor: Style.withAlpha(Style.secondaryContainer, 1)
            iconColor: Style.onSecondaryContainer
            tooltipText: root.closeTooltipText || I18n.tr("Close", "window close button tooltip")
            Accessible.name: root.closeTooltipText || I18n.tr("Close", "window close button tooltip")
            onClicked: root.closeRequested()
        }
    }
}
