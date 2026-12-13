//@ pragma Env QT_WAYLAND_DISABLE_WINDOWDECORATION=1
//@ pragma Env QSG_RENDER_LOOP=threaded
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Material
//@ pragma UseQApplication
//@ pragma AppId co.frontyard.dplayer
//@ pragma RenderControl
//@ pragma DiskCache

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Common as DC
import qs.Modules
import qs.Services

ShellRoot {
    id: root

    readonly property var log: Log.scoped("Shell")
    readonly property bool enableHotReload: Quickshell.env("DPLAYER_ENABLE_HOTRELOAD") === "1" || Quickshell.env("DPLAYER_ENABLE_HOTRELOAD") === "true"

    Component.onCompleted: {
        Quickshell.watchFiles = enableHotReload;
        DC.Style.theme = Theme;
        DC.Style.settings = SettingsData;
        DC.I18n.backend = I18n;
        DC.Paths.backend = Paths;
        DC.Log.backend = Log;
        DC.Host.files = FilesService;
        DC.Host.cache = CacheData;
        DC.Host.ownWindowDecorations = Qt.binding(() => SettingsData.windowTitleBars);
        if (Quickshell.env("DPLAYER_START_HIDDEN") !== "1")
            playerWindow.visible = true;
    }

    function showWindow() {
        playerWindow.visible = true;
        const t = playerWindow.toplevel;
        if (t) {
            if (t.minimized)
                t.minimized = false;
            t.activate();
        }
    }

    Connections {
        target: DuxPlayerService
        function onWindowActionRequested(action) {
            switch (action) {
            case "show":
                root.showWindow();
                break;
            case "hide":
                playerWindow.visible = false;
                break;
            case "toggle":
                if (playerWindow.visible)
                    playerWindow.visible = false;
                else
                    root.showWindow();
                break;
            }
        }
    }

    PlayerWindow {
        id: playerWindow
        visible: false
    }
}
