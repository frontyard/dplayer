pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Common
import qs.DCommon.Widgets

// Generic track picker popup shared by the audio and subtitle buttons.
// Entries: [{ "id": int, "title": string, "selected": bool }]
DMenu {
    id: root

    property var entries: []
    signal trackPicked(int id)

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

    Repeater {
        model: root.entries

        DMenuItem {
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
