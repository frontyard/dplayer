#include <QQmlExtensionPlugin>

#include "mpvitem.h"

class DuxPlayerPlugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)

public:
    void registerTypes(const char *uri) override {
        qmlRegisterType<MpvItem>(uri, 1, 0, "MpvItem");
    }
};

#include "duxplayerplugin.moc"
