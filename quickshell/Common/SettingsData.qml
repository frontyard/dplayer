pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Common as DC
import "SettingsDefaults.js" as Defaults

Singleton {
    id: root

    property bool popoutElevationEnabled: true
    property bool scrollbarsEnabled: true
    property int textRenderType: DC.Style.TextRenderType.Qt
    property int textRenderQuality: DC.Style.TextRenderQuality.Default
    property bool blurBorderEnabled: true
    property real blurBorderOpacity: 0.35
    property real blurLayerOutlineOpacity: 0
    property string blurBorderColor: "outline"
    property string blurBorderCustomColor: "#ffffff"
    property bool scrollShadowsEnabled: true
    property real sectionDividerOpacity: 0.1
    property bool switchStateIcons: false
    property bool showExtensions: true
    property string dateFormat: "locale"
    property int fileNameSize: 0

    property alias themeMode: adapter.themeMode
    property alias colorSource: adapter.colorSource
    property alias presetTheme: adapter.presetTheme
    property alias customThemeFile: adapter.customThemeFile
    property alias radiusStrength: adapter.radiusStrength
    property alias density: adapter.density
    property alias motionDuration: adapter.motionDuration
    property alias reduceMotion: adapter.reduceMotion
    property alias springBounce: adapter.springBounce
    property alias enableRippleEffects: adapter.enableRippleEffects
    property alias fontSource: adapter.fontSource
    property alias fontFamily: adapter.fontFamily
    property alias monoFontFamily: adapter.monoFontFamily
    property alias displayFontFamily: adapter.displayFontFamily
    property alias fontWeight: adapter.fontWeight
    property alias fontScale: adapter.fontScale
    property alias focusRingEnabled: adapter.focusRingEnabled
    property alias focusRingWidth: adapter.focusRingWidth
    property alias focusRingColor: adapter.focusRingColor
    property alias floatingWindowTransparency: adapter.floatingWindowTransparency
    property alias floatingWindowForegroundLayers: adapter.floatingWindowForegroundLayers
    property alias floatingWindowForegroundTransparency: adapter.floatingWindowForegroundTransparency
    property alias blurEnabled: adapter.blurEnabled
    property alias language: adapter.language

    property alias controlsAutoHide: adapter.controlsAutoHide
    property alias controlsHideDelay: adapter.controlsHideDelay
    property alias controlsFadeDurationMs: adapter.controlsFadeDurationMs
    property alias volumeStep: adapter.volumeStep
    property alias seekStep: adapter.seekStep
    property alias rememberVolume: adapter.rememberVolume
    property alias resizeWindowToVideo: adapter.resizeWindowToVideo
    property alias openBehavior: adapter.openBehavior
    property alias osdEnabled: adapter.osdEnabled
    property alias osdPosition: adapter.osdPosition
    property alias osdSlideDurationMs: adapter.osdSlideDurationMs
    property alias osdFadeDurationMs: adapter.osdFadeDurationMs
    property alias osdVisibleDurationMs: adapter.osdVisibleDurationMs
    property alias autoShowSubtitles: adapter.autoShowSubtitles
    property alias subtitleFontSize: adapter.subtitleFontSize
    property alias subtitleBottomMargin: adapter.subtitleBottomMargin
    property alias subtitleSlideDurationMs: adapter.subtitleSlideDurationMs
    // Playback state, not a user-facing setting: restored once at startup when rememberVolume is on.
    property alias lastVolume: adapter.lastVolume

    // DCommon rows read these through DC.Style.settings to offer a reset chip.
    function hasSetting(key) {
        return Defaults.has(key);
    }

    function defaultFor(key) {
        return Defaults.value(key, density);
    }

    function isDefault(keys) {
        for (const key of keys) {
            if (root[key] !== defaultFor(key))
                return false;
        }
        return true;
    }

    function resetToDefault(keys) {
        for (const key of keys)
            root[key] = defaultFor(key);
    }

    function setDensity(next) {
        const moved = Defaults.transition(root, density, next);
        density = next;
        for (const key in moved)
            root[key] = moved[key];
    }

    function flush() {
        store.flush();
    }

    // DMS keeps its personal preferences (corner radius, density,
    // transparency, blur, motion) in ~/.config/dms/settings.json — private
    // config, unlike the published colors/typography caches. When present we
    // seed any key still at our hardcoded default with the shell's value, so
    // the player follows the same look. Explicitly set values (local file)
    // always win.
    readonly property string dmsSettingsDir: {
        const xdg = Quickshell.env("XDG_CONFIG_HOME");
        return ((xdg && xdg !== "") ? xdg : Quickshell.env("HOME") + "/.config");
    }
    property bool useLegacyDmsConfig: false
    readonly property string dmsSettingsPath: dmsSettingsDir + (useLegacyDmsConfig ? "/DankMaterialShell" : "/dms") + "/settings.json"

    readonly property var dmsKeyMap: ({
            "radiusStrength": "radiusStrength",
            "density": "density",
            "popupTransparency": "floatingWindowTransparency",
            "foregroundLayerTransparency": "floatingWindowForegroundTransparency",
            "blurForegroundLayers": "floatingWindowForegroundLayers",
            "reduceMotion": "reduceMotion",
            "language": "language"
        })

    function mergeDmsSettings(text) {
        let dms;
        try {
            dms = JSON.parse(text);
        } catch (e) {
            return;
        }
        if (!dms || typeof dms !== "object")
            return;
        store.blockSave = true;
        for (const dmsKey in dmsKeyMap) {
            const localKey = dmsKeyMap[dmsKey];
            const v = dms[dmsKey];
            if (v !== undefined && adapter[localKey] === Defaults.value(localKey, adapter.density))
                adapter[localKey] = v;
        }
        store.blockSave = false;
    }

    FileView {
        id: dmsSettingsFile
        path: root.dmsSettingsPath
        watchChanges: true
        printErrors: false
        onLoaded: root.mergeDmsSettings(text() ?? "")
        onFileChanged: reload()
        onLoadFailed: {
            if (!root.useLegacyDmsConfig) {
                root.useLegacyDmsConfig = true;
            }
        }
    }

    Component.onCompleted: store.read()
    Component.onDestruction: flush()

    JsonStore {
        id: store

        name: "settings"
        path: Paths.configDir + "/ui-settings.json"
        watchChanges: true

        adapter: JsonAdapter {
            id: adapter
            property string themeMode: "auto"
            property string colorSource: "auto"
            property string presetTheme: "purple"
            property string customThemeFile: ""
            property int radiusStrength: 50
            property string density: "comfortable"
            property int motionDuration: 2
            property bool reduceMotion: false
            property int springBounce: 1
            property bool enableRippleEffects: true
            property string fontSource: "auto"
            property string fontFamily: ""
            property string monoFontFamily: ""
            property string displayFontFamily: ""
            property int fontWeight: 400
            property real fontScale: 1.0
            property bool focusRingEnabled: true
            property real focusRingWidth: 1.5
            property string focusRingColor: "primary"
            property real floatingWindowTransparency: 1.0
            property bool floatingWindowForegroundLayers: true
            property real floatingWindowForegroundTransparency: 1.0
            property bool blurEnabled: false
            property string language: ""

            property bool controlsAutoHide: true
            property int controlsHideDelay: 3
            property int controlsFadeDurationMs: 200
            property int volumeStep: 5
            property int seekStep: 5
            property bool rememberVolume: true
            property bool resizeWindowToVideo: false
            property string openBehavior: "append"
            property bool osdEnabled: true
            property string osdPosition: "top"
            property int osdSlideDurationMs: 150
            property int osdFadeDurationMs: 250
            property int osdVisibleDurationMs: 1200
            property bool autoShowSubtitles: true
            property int subtitleFontSize: 22
            property int subtitleBottomMargin: 50
            property int subtitleSlideDurationMs: 150
            property real lastVolume: -1
        }
    }
}
