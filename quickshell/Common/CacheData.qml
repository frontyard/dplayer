pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common

// Volatile cache state shared with DCommon through Host.cache. Persisted
// under the cache directory; losing it only resets picker state.
Singleton {
    id: root

    property var fileBrowserSettings: ({})
    property var sidebarWidths: ({})

    function saveCache() {
        store.save();
    }

    readonly property JsonStore store: JsonStore {
        path: Paths.strip(Paths.cache) + "/cache.json"
        name: "cache"
        serialize: () => JSON.stringify({
                    "fileBrowserSettings": root.fileBrowserSettings,
                    "sidebarWidths": root.sidebarWidths
                })
        parse: text => {
            const data = store.objectFrom(text);
            if (data?.fileBrowserSettings)
                root.fileBrowserSettings = data.fileBrowserSettings;
            if (data?.sidebarWidths)
                root.sidebarWidths = data.sidebarWidths;
        }
    }
}
