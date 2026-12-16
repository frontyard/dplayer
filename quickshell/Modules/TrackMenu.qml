pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.FileBrowser

// Generic track picker popup shared by the audio and subtitle buttons.
// Entries: [{ "id": int, "title": string, "selected": bool }]
FileMenu {
    id: root

    property var entries: []
    signal trackPicked(int id)

    function openAbove(anchor) {
        parent = anchor;
        const anchorX = anchor.mapToItem(null, 0, 0).x;
        const fitsRight = anchorX + width + FileBrowserMetrics.menuMargin <= anchor.Window.width;
        x = fitsRight ? 0 : anchor.width - width;
        y = Qt.binding(() => -height - 8);
        open();
    }

    Repeater {
        model: root.entries

        FileMenuItem {
            required property var modelData
            text: modelData.title
            checked: modelData.selected
            onClicked: {
                root.close();
                root.trackPicked(modelData.id);
            }
        }
    }
}
