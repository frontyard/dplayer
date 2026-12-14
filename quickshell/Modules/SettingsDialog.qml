import QtQuick
import qs.Common
import qs.DCommon.Settings
import qs.DCommon.Widgets

DDialog {
    id: root

    embedded: false
    opened: false
    title: I18n.tr("Settings", "settings dialog title")
    maximumWidth: 620
    onAccepted: opened = false
    onRejected: opened = false

    Column {
        width: parent.width
        spacing: SettingsMetrics.cardGap

        SettingsCard {
            title: I18n.tr("Behavior", "settings behavior card title")

            SettingsToggleRow {
                settingKey: "closeToTray"
                iconName: "minimize"
                text: I18n.tr("Close to tray", "settings close to tray row")
                description: I18n.tr("Keep the player running in the system tray when the window is closed. Playback pauses while the window is hidden.", "settings close to tray description")
                checked: SettingsData.closeToTray
                onToggled: checked => SettingsData.closeToTray = checked
            }

            SettingsToggleRow {
                settingKey: "autoFitWindow"
                iconName: "fit_screen"
                text: I18n.tr("Resize window to video", "settings autofit row")
                description: I18n.tr("Fit the window to the video's aspect ratio when playback starts.", "settings autofit description")
                checked: SettingsData.autoFitWindow
                onToggled: checked => SettingsData.autoFitWindow = checked
            }

            SettingsToggleRow {
                settingKey: "controlsAutoHide"
                iconName: "visibility_off"
                text: I18n.tr("Auto-hide controls", "settings autohide row")
                description: I18n.tr("Fade out the controls during playback. Move the mouse to bring them back.", "settings autohide description")
                checked: SettingsData.controlsAutoHide
                onToggled: checked => SettingsData.controlsAutoHide = checked
            }

            SettingsToggleRow {
                settingKey: "rememberVolume"
                iconName: "volume_up"
                text: I18n.tr("Remember volume", "settings remember volume row")
                description: I18n.tr("Restore the last volume when the player starts.", "settings remember volume description")
                checked: SettingsData.rememberVolume
                onToggled: checked => SettingsData.rememberVolume = checked
            }
        }

        SettingsCard {
            title: I18n.tr("Playback", "settings playback card title")

            SettingsSliderRow {
                settingKey: "volumeStep"
                iconName: "equalizer"
                text: I18n.tr("Volume step", "settings volume step row")
                description: I18n.tr("Volume change per scroll step.", "settings volume step description")
                value: SettingsData.volumeStep
                minimum: 1
                maximum: 20
                unit: "%"
                onSliderValueChanged: newValue => SettingsData.volumeStep = newValue
            }

            SettingsSliderRow {
                settingKey: "seekStep"
                iconName: "fast_forward"
                text: I18n.tr("Seek step", "settings seek step row")
                description: I18n.tr("Seconds to skip with the left and right arrow keys.", "settings seek step description")
                value: SettingsData.seekStep
                minimum: 1
                maximum: 30
                unit: "s"
                onSliderValueChanged: newValue => SettingsData.seekStep = newValue
            }
        }

        SettingsCard {
            title: I18n.tr("Appearance", "settings appearance card title")

            SettingsButtonGroupRow {
                settingKey: "themeMode"
                iconName: "contrast"
                text: I18n.tr("Theme", "settings theme row")
                description: I18n.tr("Color scheme the player follows.", "settings theme description")
                model: [I18n.tr("System", "settings theme system option"), I18n.tr("Light", "settings theme light option"), I18n.tr("Dark", "settings theme dark option")]
                values: ["auto", "light", "dark"]
                value: SettingsData.themeMode
                onValueSelected: value => SettingsData.themeMode = value
            }

            SettingsToggleRow {
                settingKey: "windowTitleBars"
                iconName: "web_asset"
                text: I18n.tr("Window title bar", "settings title bar row")
                description: I18n.tr("Show the player's own title bar with window controls.", "settings title bar description")
                checked: SettingsData.windowTitleBars
                onToggled: checked => SettingsData.windowTitleBars = checked
            }
        }
    }

    actions: [
        DButton {
            text: I18n.tr("Close", "settings dialog close button")
            onClicked: root.rejected()
        }
    ]
}
