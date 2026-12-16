pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.DCommon.Settings as DQS

DQS.SettingsRow {
    id: root

    property var keys: []

    keywords: I18n.tr("keyboard shortcut hotkey key binding", "settings search keywords, space separated, add synonyms in your language") + " " + root.keys.join(" ")
    Accessible.description: root.keys.join(I18n.tr(" or ", "separator between alternative keyboard shortcuts in accessibility descriptions"))

    Row {
        spacing: Theme.spacingXXS

        Repeater {
            model: root.keys

            DKeycap {
                required property string modelData

                text: modelData
            }
        }
    }
}
