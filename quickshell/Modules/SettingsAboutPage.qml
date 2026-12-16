pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.DCommon.Settings as DQS

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property string githubUrl: "https://github.com/frontyard/dvideo"
    readonly property string licenseUrl: githubUrl + "/blob/master/LICENSE"
    readonly property string version: DuxVideoService.daemonVersion.match(/^v?(\d+\.\d+)/)?.[1] ?? ""

    function host(url) {
        return url.replace(/^https?:\/\//, "").replace(/\/$/, "");
    }

    DQS.SettingsPage {
        DHeroCard {
            brand: I18n.tr("Dux Video", "application name")
            caption: root.version ? `dvideo ${root.version}` : "dvideo"
        }

        DQS.SettingsGroup {
            DQS.SettingsLinkRow {
                iconName: "code"
                title: I18n.tr("GitHub", "about page resource button")
                keywords: I18n.tr("source code repository issues", "settings search keywords, space separated, add synonyms in your language")
                subtitle: root.host(root.githubUrl)
                url: root.githubUrl
            }
        }

        DQS.SettingsCard {
            title: I18n.tr("Backend", "about page daemon section header")

            DQS.SettingsRow {
                title: I18n.tr("Version", "about page daemon version column label")
                keywords: I18n.tr("daemon release build", "settings search keywords, space separated, add synonyms in your language")
                trailingBadge: DuxVideoService.daemonVersion || "—"
            }

            DQS.SettingsRow {
                title: I18n.tr("API", "about page daemon api version column label")
                keywords: I18n.tr("daemon protocol", "settings search keywords, space separated, add synonyms in your language")
                trailingBadge: DuxVideoService.apiVersion > 0 ? `v${DuxVideoService.apiVersion}` : "—"
            }

            DQS.SettingsRow {
                title: I18n.tr("Status", "about page daemon status column label")
                keywords: I18n.tr("daemon connected offline socket", "settings search keywords, space separated, add synonyms in your language")
                trailingBadge: DuxVideoService.connected ? I18n.tr("Connected", "about page daemon status value") : I18n.tr("Offline", "about page daemon status value")

                DBadge {
                    color: DuxVideoService.connected ? Theme.success : Theme.error
                }
            }

            DQS.SettingsRow {
                title: I18n.tr("Socket", "about page daemon socket row label")
                keywords: I18n.tr("daemon path unix", "settings search keywords, space separated, add synonyms in your language")
                subtitle: DuxVideoService.socketPath || "—"
            }
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: I18n.tr("MIT License", "about page license footer link")
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.primary

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Qt.openUrlExternally(root.licenseUrl)
            }
        }
    }
}
