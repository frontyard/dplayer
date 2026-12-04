pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services

Singleton {
    id: root

    // org.freedesktop.appearance color-scheme: 0 = no preference, 1 = prefer dark, 2 = prefer light
    property int systemColorScheme: 0
    property bool available: false
    // desktop accent as hex (GNOME 47+/KDE Plasma 6); empty when the desktop exposes none
    property string accentColor: "#FF7800"
    readonly property bool accentAvailable: accentColor !== ""

    // Only 1 is explicit dark: GNOME reports light mode as 0, never 2
    readonly property bool systemPrefersLight: available && systemColorScheme !== 1

    function _apply(data) {
        if (!data)
            return;
        available = data.available === true;
        systemColorScheme = data.colorScheme || 0;
        accentColor = data.accentColor || "";
    }

    function refresh() {
        DuxPlayerService.call("system.colorScheme.get", null, result => {
            if (result.error)
                return;
            root._apply(result);
        });
    }

    Component.onCompleted: {
        DuxPlayerService.subscribeTopic("system", data => root._apply(data));
        if (DuxPlayerService.connected)
            refresh();
    }

    Connections {
        target: DuxPlayerService

        function onConnectedChanged() {
            if (DuxPlayerService.connected)
                root.refresh();
        }
    }
}
