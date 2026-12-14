pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services

// Bridge between the DCommon file browser contract (Host.files) and the
// daemon's files.* IPC methods. Watch events arrive on per-watch topics
// (files:<id>), size scans on the shared "sizes" topic.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property bool connected: DuxVideoService.connected
    readonly property var capabilities: ({
            "mkdir": true,
            "rename": true,
            "trash": true,
            "search": false
        })

    property var userDirs: []
    property bool _sizesSubscribed: false

    signal watchEvent(var data)
    signal sizeEvent(var data)

    Component.onCompleted: {
        if (DuxVideoService.connected)
            refreshUserDirs();
    }

    Connections {
        target: DuxVideoService

        function onConnectedChanged() {
            if (DuxVideoService.connected)
                root.refreshUserDirs();
        }
    }

    function refreshUserDirs() {
        DuxVideoService.call("files.userDirs", null, result => {
            if (!result.error)
                root.userDirs = result.dirs || [];
        });
    }

    // DirectoryModel sends sortKey/sortDesc; the daemon wants sort/desc.
    function translateOptions(options) {
        const out = {};
        if (!options)
            return out;
        for (const key in options) {
            switch (key) {
            case "sortKey":
                out.sort = options[key];
                break;
            case "sortDesc":
                out.desc = options[key];
                break;
            default:
                out[key] = options[key];
            }
        }
        return out;
    }

    // One stable handler reference for all watch topics so unwatch can
    // unsubscribe again; consumers filter events by watchId themselves.
    function _forwardWatch(data) {
        root.watchEvent(data);
    }

    function watch(path, options, callback) {
        const params = translateOptions(options);
        params.path = path;
        DuxVideoService.call("files.watch", params, result => {
            if (!result.error && result.topic)
                DuxVideoService.subscribeTopic(result.topic, root._forwardWatch);
            callback?.(result);
        });
    }

    function unwatch(watchId) {
        DuxVideoService.call("files.unwatch", {
            "watchId": watchId
        }, null);
        DuxVideoService.unsubscribeTopic("files:" + watchId, root._forwardWatch);
    }

    function page(watchId, options, callback) {
        const params = translateOptions(options);
        params.watchId = watchId;
        DuxVideoService.call("files.list", params, callback);
    }

    function list(path, options, callback) {
        const params = translateOptions(options);
        params.path = path;
        DuxVideoService.call("files.list", params, callback);
    }

    function stat(path, callback) {
        DuxVideoService.call("files.stat", {
            "path": path
        }, callback);
    }

    function count(paths, includeHidden, callback) {
        DuxVideoService.call("files.count", {
            "paths": paths,
            "includeHidden": includeHidden
        }, callback);
    }

    function resolveLocation(text, path, callback) {
        DuxVideoService.call("files.resolveLocation", {
            "text": text,
            "path": path
        }, callback);
    }

    function thumbnails(paths, size, watchId, callback) {
        DuxVideoService.call("files.thumbnail", {
            "paths": paths,
            "size": size,
            "watchId": watchId
        }, callback);
    }

    function preview(path, bytes, callback) {
        DuxVideoService.call("files.preview", {
            "path": path,
            "bytes": bytes
        }, callback);
    }

    function imageSize(path, callback) {
        DuxVideoService.call("files.imageSize", {
            "path": path
        }, callback);
    }

    function scanSize(paths, callback) {
        if (!_sizesSubscribed) {
            _sizesSubscribed = true;
            DuxVideoService.subscribeTopic("sizes", data => root.sizeEvent(data));
        }
        DuxVideoService.call("files.size", {
            "paths": paths
        }, callback);
    }

    function cancelScan(scanId) {
        DuxVideoService.call("files.sizeCancel", {
            "scanId": scanId
        }, null);
    }

    function mkdir(path, callback) {
        DuxVideoService.call("files.mkdir", {
            "path": path
        }, callback);
    }

    function rename(path, name, callback) {
        DuxVideoService.call("files.rename", {
            "path": path,
            "name": name
        }, callback);
    }

    function trash(paths, callback) {
        DuxVideoService.call("files.trash", {
            "paths": paths
        }, callback);
    }
}
