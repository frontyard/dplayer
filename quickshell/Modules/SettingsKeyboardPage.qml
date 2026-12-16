pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Settings as DQS

DQS.SettingsPage {
    DQS.SettingsCard {
        title: I18n.tr("Playback", "keyboard shortcuts playback section title")

        SettingsKeybindingRow {
            title: I18n.tr("Play or pause", "keyboard shortcut row title")
            keys: ["Space", "K"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Seek backward", "keyboard shortcut row title")
            keys: ["Left"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Seek forward", "keyboard shortcut row title")
            keys: ["Right"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Seek backward one second", "keyboard shortcut row title")
            keys: ["Shift+Left"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Seek forward one second", "keyboard shortcut row title")
            keys: ["Shift+Right"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Seek backward one minute", "keyboard shortcut row title")
            keys: ["Down"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Seek forward one minute", "keyboard shortcut row title")
            keys: ["Up"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Step backward one frame", "keyboard shortcut row title")
            keys: [","]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Step forward one frame", "keyboard shortcut row title")
            keys: ["."]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Decrease playback speed", "keyboard shortcut row title")
            keys: ["["]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Increase playback speed", "keyboard shortcut row title")
            keys: ["]"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Mute or unmute", "keyboard shortcut row title")
            keys: ["M"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Loop file", "keyboard shortcut row title")
            keys: ["L"]
        }
    }

    DQS.SettingsCard {
        title: I18n.tr("Tracks", "keyboard shortcuts tracks section title")

        SettingsKeybindingRow {
            title: I18n.tr("Cycle audio track", "keyboard shortcut row title")
            keys: ["#"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Cycle subtitle track", "keyboard shortcut row title")
            keys: ["J"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Show or hide subtitles", "keyboard shortcut row title")
            keys: ["V"]
        }
    }

    DQS.SettingsCard {
        title: I18n.tr("Window", "keyboard shortcuts window section title")

        SettingsKeybindingRow {
            title: I18n.tr("Fullscreen", "keyboard shortcut row title")
            keys: ["F"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Cycle aspect ratio", "keyboard shortcut row title")
            keys: ["A"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Show or hide playlist", "keyboard shortcut row title")
            keys: ["B"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Open file", "keyboard shortcut row title")
            keys: ["O"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Leave fullscreen or close panels", "keyboard shortcut row title")
            keys: ["Esc"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Quit", "keyboard shortcut row title")
            keys: ["Q"]
        }
    }

    DQS.SettingsCard {
        title: I18n.tr("Settings", "keyboard shortcuts settings section title")

        SettingsKeybindingRow {
            title: I18n.tr("Move to next section", "keyboard shortcut row title")
            keys: ["Down", "J"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Move to previous section", "keyboard shortcut row title")
            keys: ["Up", "K"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Open highlighted section", "keyboard shortcut row title")
            keys: ["Space", "Enter"]
        }

        SettingsKeybindingRow {
            title: I18n.tr("Clear search or close settings", "keyboard shortcut row title")
            keys: ["Esc"]
        }
    }
}
