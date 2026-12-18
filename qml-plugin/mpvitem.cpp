#include "mpvitem.h"

#include <clocale>

#include <qguiapplication_platform.h>

#include <QGuiApplication>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QQuickWindow>
#include <QDebug>

namespace {

// ---- mpv_node <-> QVariant conversion -------------------------------------

QVariant nodeToVariant(const mpv_node *node) {
    switch (node->format) {
    case MPV_FORMAT_STRING:
        return QString::fromUtf8(node->u.string);
    case MPV_FORMAT_FLAG:
        return static_cast<bool>(node->u.flag);
    case MPV_FORMAT_INT64:
        return static_cast<qint64>(node->u.int64);
    case MPV_FORMAT_DOUBLE:
        return node->u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList list;
        list.reserve(node->u.list->num);
        for (int i = 0; i < node->u.list->num; ++i)
            list.append(nodeToVariant(&node->u.list->values[i]));
        return list;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap map;
        for (int i = 0; i < node->u.list->num; ++i)
            map.insert(QString::fromUtf8(node->u.list->keys[i]),
                       nodeToVariant(&node->u.list->values[i]));
        return map;
    }
    case MPV_FORMAT_BYTE_ARRAY: {
        const auto *ba = node->u.ba;
        return QByteArray(static_cast<const char *>(ba->data), static_cast<int>(ba->size));
    }
    default:
        return {};
    }
}

// Owns the scratch memory a variantToNode tree points into: every container
// gets its own heap allocation so nothing is ever relocated.
struct NodeStorage {
    QList<QByteArray> strings;
    QList<mpv_node *> nodeAllocs;
    QList<mpv_node_list *> listAllocs;
    QList<char **> keyAllocs;

    ~NodeStorage() {
        for (mpv_node *p : nodeAllocs)
            delete[] p;
        for (mpv_node_list *p : listAllocs)
            delete p;
        for (char **p : keyAllocs)
            delete[] p;
    }
};

void variantToNode(const QVariant &value, mpv_node *node, NodeStorage *storage) {
    switch (value.typeId()) {
    case QMetaType::Bool:
        node->format = MPV_FORMAT_FLAG;
        node->u.flag = value.toBool();
        return;
    case QMetaType::Int:
    case QMetaType::UInt:
    case QMetaType::LongLong:
    case QMetaType::ULongLong:
        node->format = MPV_FORMAT_INT64;
        node->u.int64 = value.toLongLong();
        return;
    case QMetaType::Float:
    case QMetaType::Double:
        node->format = MPV_FORMAT_DOUBLE;
        node->u.double_ = value.toDouble();
        return;
    case QMetaType::QVariantList: {
        const QVariantList src = value.toList();
        mpv_node *values = new mpv_node[src.size()];
        storage->nodeAllocs.append(values);
        mpv_node_list *list = new mpv_node_list{static_cast<int>(src.size()), values, nullptr};
        storage->listAllocs.append(list);
        node->format = MPV_FORMAT_NODE_ARRAY;
        node->u.list = list;
        for (int i = 0; i < src.size(); ++i)
            variantToNode(src.at(i), values + i, storage);
        return;
    }
    case QMetaType::QVariantMap: {
        const QVariantMap src = value.toMap();
        mpv_node *values = new mpv_node[src.size()];
        char **keys = new char *[src.size()];
        storage->nodeAllocs.append(values);
        storage->keyAllocs.append(keys);
        mpv_node_list *list = new mpv_node_list{static_cast<int>(src.size()), values, keys};
        storage->listAllocs.append(list);
        node->format = MPV_FORMAT_NODE_MAP;
        node->u.list = list;
        int i = 0;
        for (auto it = src.constBegin(); it != src.constEnd(); ++it, ++i) {
            storage->strings.append(it.key().toUtf8());
            keys[i] = const_cast<char *>(storage->strings.last().constData());
            variantToNode(it.value(), values + i, storage);
        }
        return;
    }
    default:
        storage->strings.append(value.toString().toUtf8());
        node->format = MPV_FORMAT_STRING;
        node->u.string = const_cast<char *>(storage->strings.last().constData());
        return;
    }
}

void *getProcAddress(void * /*ctx*/, const char *name) {
    QOpenGLContext *ctx = QOpenGLContext::currentContext();
    return ctx ? reinterpret_cast<void *>(ctx->getProcAddress(name)) : nullptr;
}

} // namespace

// ---- MpvRenderer ------------------------------------------------------------

class MpvRenderer : public QQuickFramebufferObject::Renderer {
public:
    explicit MpvRenderer(const MpvItem *item) : m_mpv(item->m_mpv), m_item(item) {
        // The item owns the render context (see mpvitem.h); it is created here
        // lazily on the render thread where a GL context is current.
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override {
        QOpenGLFramebufferObjectFormat format;
        format.setAttachment(QOpenGLFramebufferObject::CombinedDepthStencil);
        return new QOpenGLFramebufferObject(size, format);
    }

    void render() override {
        MpvItem *item = const_cast<MpvItem *>(m_item);
        QMutexLocker lock(&item->m_glMutex);
        if (!m_mpv)
            return;

        if (!item->m_gl) {
            // Passing the Wayland display enables dmabuf/vaapi zero-copy hwdec
            // interop; without it mpv falls back to vaapi-copy, which is too
            // slow for 4K60/8K content.
            wl_display *wlDisplay = nullptr;
#if QT_CONFIG(wayland)
            if (auto *nativeApp = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>())
                wlDisplay = nativeApp->display();
#endif
            mpv_opengl_init_params glInit{getProcAddress, nullptr};
            mpv_render_param params[] = {
                {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
                {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glInit},
                {MPV_RENDER_PARAM_WL_DISPLAY, wlDisplay},
                {MPV_RENDER_PARAM_INVALID, nullptr},
            };
            if (mpv_render_context_create(&item->m_gl, m_mpv, params) < 0) {
                qWarning("MpvItem: failed to create mpv render context");
                return;
            }
            mpv_render_context_set_update_callback(item->m_gl, MpvItem::renderUpdateCallback,
                                                   item);
            // mpv's libmpv VO requires this context before it initializes
            // video; open calls issued earlier are parked in m_pendingOpens.
            if (!item->m_ctxReady.exchange(true))
                emit item->renderContextReady();
        }

        QOpenGLFramebufferObject *fbo = framebufferObject();
        mpv_opengl_fbo mpvFbo{
            .fbo = static_cast<int>(fbo->handle()),
            .w = fbo->size().width(),
            .h = fbo->size().height(),
            .internal_format = 0,
        };
        // Qt FBO textures sample bottom-up; mpv renders top-down. mirrorVertically
        // is off, so the frame must be drawn unflipped to land right-side up.
        int flipY = 0;
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &mpvFbo},
            {MPV_RENDER_PARAM_FLIP_Y, &flipY},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        mpv_render_context_render(item->m_gl, params);
        mpv_render_context_report_swap(item->m_gl);

        // Repaint at display rate while mpv has new frames queued. The signal
        // is queued to the GUI thread — update() itself must never be called
        // from the render thread (it mutates the GUI-side dirty list, which
        // spins updateDirtyNodes forever when done mid-sync).
        if (mpv_render_context_update(item->m_gl) & MPV_RENDER_UPDATE_FRAME)
            emit item->renderUpdateRequested();
    }

private:
    mpv_handle *m_mpv;
    const MpvItem *m_item;
};

// ---- MpvItem -----------------------------------------------------------------

MpvItem::MpvItem(QQuickItem *parent) : QQuickFramebufferObject(parent) {
    setMirrorVertically(false);

    // mpv refuses to run under a locale whose LC_NUMERIC is not "C".
    setlocale(LC_NUMERIC, "C");

    m_mpv = mpv_create();
    if (!m_mpv) {
        qWarning("MpvItem: mpv_create failed");
        return;
    }

    loadOption("vo", "libmpv");
    loadOption("idle", "yes");
    loadOption("keep-open", "yes");
    // GPU decode: auto-safe lets mpv pick vaapi/dmabuf-interop etc. on the
    // "auto" lets mpv pick a zero-copy interop hwdec (vaapi/dmabuf-wayland)
    // now that the render context advertises wl_display; falls back to
    // vaapi-copy/software where interop is unavailable. DVIDEO_HWDEC
    // overrides (e.g. "no", "vaapi-copy").
    const QByteArray hwdecEnv = qgetenv("DVIDEO_HWDEC");
    loadOption("hwdec", hwdecEnv.isEmpty() ? "auto" : hwdecEnv.constData());
    // Volume rides mpv's internal softvol, so the AO is just the output
    // path. DVIDEO_AO overrides (e.g. "pipewire").
    const QByteArray aoEnv = qgetenv("DVIDEO_AO");
    loadOption("ao", aoEnv.isEmpty() ? "pulse" : aoEnv.constData());
    loadOption("config", "no");
    loadOption("input-default-bindings", "no");
    loadOption("input-vo-keyboard", "no");
    loadOption("osd-level", "0");
    // Subtitles are rendered by the app's own overlay from daemon-extracted
    // cues, never by mpv: sid=no keeps mpv from even decoding them, which
    // also sidesteps libass bitmap-format cost. Subtitle tracks still appear
    // in track-list regardless of this selection.
    loadOption("sid", "no");
    loadOption("sub-visibility", "no");
    // Screenshots land in ~/Pictures with a dvideo prefix; mpv writes them
    // asynchronously after the screenshot command.
    const QByteArray shotDir = qgetenv("HOME") + "/Pictures";
    loadOption("screenshot-directory", shotDir.constData());
    loadOption("screenshot-template", "dvideo-%n");

    if (mpv_initialize(m_mpv) < 0) {
        qWarning("MpvItem: mpv_initialize failed");
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
        return;
    }

    mpv_request_log_messages(m_mpv, "warn");

    observe("time-pos", MPV_FORMAT_DOUBLE);
    observe("duration", MPV_FORMAT_DOUBLE);
    observe("pause", MPV_FORMAT_FLAG);
    observe("volume", MPV_FORMAT_DOUBLE);
    observe("mute", MPV_FORMAT_FLAG);
    observe("speed", MPV_FORMAT_DOUBLE);
    observe("media-title", MPV_FORMAT_STRING);
    observe("path", MPV_FORMAT_STRING);
    observe("idle-active", MPV_FORMAT_FLAG);
    observe("eof-reached", MPV_FORMAT_FLAG);
    observe("seeking", MPV_FORMAT_FLAG);
    observe("paused-for-cache", MPV_FORMAT_FLAG);
    observe("cache-buffering-state", MPV_FORMAT_INT64);
    observe("playlist-count", MPV_FORMAT_INT64);
    observe("playlist-pos", MPV_FORMAT_INT64);
    observe("playlist", MPV_FORMAT_NODE);
    observe("track-list", MPV_FORMAT_NODE);
    observe("metadata", MPV_FORMAT_NODE);
    observe("video-params", MPV_FORMAT_NODE);
    observe("loop-file", MPV_FORMAT_STRING);
    observe("loop-playlist", MPV_FORMAT_STRING);
    observe("aid", MPV_FORMAT_INT64);
    observe("sid", MPV_FORMAT_INT64);
    observe("sub-visibility", MPV_FORMAT_FLAG);
    observe("hwdec", MPV_FORMAT_STRING);
    observe("hwdec-current", MPV_FORMAT_STRING);

    connect(this, &MpvItem::renderUpdateRequested, this, [this] { update(); });
    connect(this, &MpvItem::eventUpdateRequested, this, &MpvItem::dispatchMpvEvents, Qt::QueuedConnection);
    connect(this, &MpvItem::renderContextReady, this, [this] {
        const QList<PendingOpen> pending = m_pendingOpens;
        m_pendingOpens.clear();
        m_openQueueActive = false;
        for (const PendingOpen &pendingOpen : pending) {
            if (pendingOpen.append)
                openAppend(pendingOpen.url);
            else
                open(pendingOpen.url);
        }
    });

    // mpv invokes the wakeup callback on the empty->non-empty event-queue
    // transition only, so the queue must be drained to re-arm it. It can invoke
    // the callback synchronously with mpv's lock held; every drain stays queued
    // so dispatch never reenters mpv from inside the callback.
    mpv_set_wakeup_callback(m_mpv, wakeupCallback, this);
    emit eventUpdateRequested();

    m_ready = true;
    emit readyChanged();
}

MpvItem::~MpvItem() {
    // The render context must die before the handle; libmpv aborts when
    // mpv_terminate_destroy runs while a context is still alive. The mutex
    // waits out any render() call in flight on the render thread.
    {
        QMutexLocker lock(&m_glMutex);
        if (m_gl) {
            mpv_render_context_free(m_gl);
            m_gl = nullptr;
        }
    }
    if (m_mpv)
        mpv_terminate_destroy(m_mpv);
}

QQuickFramebufferObject::Renderer *MpvItem::createRenderer() const {
    return new MpvRenderer(this);
}

void MpvItem::wakeupCallback(void *ctx) {
    // May fire from any mpv thread; the queued signal hops to the GUI thread.
    emit static_cast<MpvItem *>(ctx)->eventUpdateRequested();
}

void MpvItem::renderUpdateCallback(void *ctx) {
    emit static_cast<MpvItem *>(ctx)->renderUpdateRequested();
}

bool MpvItem::loadOption(const char *name, const char *value) {
    return mpv_set_option_string(m_mpv, name, value) >= 0;
}

void MpvItem::observe(const char *name, mpv_format format) {
    quint64 id = static_cast<quint64>(m_observeIds.size() + 1);
    m_observeIds.insert(QString::fromUtf8(name), id);
    mpv_observe_property(m_mpv, id, name, format);
}

void MpvItem::dispatchMpvEvents() {
    if (!m_mpv)
        return;
    while (true) {
        mpv_event *event = mpv_wait_event(m_mpv, 0);
        if (event->event_id == MPV_EVENT_NONE)
            break;
        switch (event->event_id) {
        case MPV_EVENT_PROPERTY_CHANGE:
            handlePropertyChange(static_cast<mpv_event_property *>(event->data));
            break;
        case MPV_EVENT_FILE_LOADED:
            emit fileLoaded();
            break;
        case MPV_EVENT_END_FILE: {
            const auto *ef = static_cast<mpv_event_end_file *>(event->data);
            QString reason = QStringLiteral("unknown");
            if (ef) {
                const bool nothingToPlay = ef->error == MPV_ERROR_NOTHING_TO_PLAY && ef->playlist_entry_id > 0;
                if (nothingToPlay)
                    m_failedPlaylistEntries.insert(ef->playlist_entry_id);
                else if (ef->error == MPV_ERROR_SUCCESS && ef->playlist_entry_id > 0)
                    m_failedPlaylistEntries.remove(ef->playlist_entry_id);
                if (ef->playlist_entry_id == m_pendingPlaylistPrevEntryId) {
                    if (nothingToPlay)
                        continuePlaylistPrev(ef->playlist_entry_id);
                    else
                        m_pendingPlaylistPrevEntryId = -1;
                }
                switch (ef->reason) {
                case MPV_END_FILE_REASON_EOF: reason = QStringLiteral("eof"); break;
                case MPV_END_FILE_REASON_STOP: reason = QStringLiteral("stop"); break;
                case MPV_END_FILE_REASON_QUIT: reason = QStringLiteral("quit"); break;
                case MPV_END_FILE_REASON_ERROR: reason = QStringLiteral("error"); break;
                case MPV_END_FILE_REASON_REDIRECT: reason = QStringLiteral("redirect"); break;
                }
            }
            emit playbackEnded(reason);
            break;
        }
        case MPV_EVENT_LOG_MESSAGE: {
            const auto *msg = static_cast<mpv_event_log_message *>(event->data);
            if (msg)
                emit mpvLogMessage(QString::fromUtf8(msg->prefix),
                                   QString::fromUtf8(msg->level),
                                   QString::fromUtf8(msg->text).trimmed());
            break;
        }
        default:
            break;
        }
    }
}

template <typename T, typename Signal>
static void updateMember(T &member, const T &value, MpvItem *item, Signal signal) {
    if (member != value) {
        member = value;
        emit (item->*signal)();
    }
}

void MpvItem::handlePropertyChange(const mpv_event_property *prop) {
    if (!prop || !prop->name)
        return;
    const QString name = QString::fromUtf8(prop->name);

    if (prop->format == MPV_FORMAT_NONE) {
        if (name == QLatin1String("video-params"))
            updateMember(m_videoParams, QVariantMap(), this, &MpvItem::videoParamsChanged);
        return;
    }

    if (prop->format == MPV_FORMAT_NODE && prop->data) {
        const QVariant value = nodeToVariant(static_cast<const mpv_node *>(prop->data));
        if (name == QLatin1String("playlist")) {
            const QVariantList entries = value.toList();
            updateMember(m_playlist, entries, this, &MpvItem::playlistChanged);
            QSet<qint64> entryIds;
            for (const QVariant &entry : entries)
                entryIds.insert(entry.toMap().value(QStringLiteral("id")).toLongLong());
            const QSet<qint64> failed = m_failedPlaylistEntries;
            for (qint64 id : failed) {
                if (!entryIds.contains(id))
                    m_failedPlaylistEntries.remove(id);
            }
        } else if (name == QLatin1String("track-list")) {
            const QVariantList tracks = value.toList();
            updateMember(m_trackList, tracks, this, &MpvItem::trackListChanged);
            bool video = false;
            for (const QVariant &t : tracks) {
                const QVariantMap track = t.toMap();
                if (track.value(QStringLiteral("type")).toString() == QLatin1String("video")
                    && track.value(QStringLiteral("selected")).toBool())
                    video = true;
            }
            updateMember(m_hasVideo, video, this, &MpvItem::hasVideoChanged);
        } else if (name == QLatin1String("metadata")) {
            updateMember(m_metadata, value.toMap(), this, &MpvItem::metadataChanged);
        } else if (name == QLatin1String("video-params")) {
            updateMember(m_videoParams, value.toMap(), this, &MpvItem::videoParamsChanged);
        }
        return;
    }

    if (!prop->data)
        return;

    if (prop->format == MPV_FORMAT_DOUBLE) {
        const double v = *static_cast<double *>(prop->data);
        if (name == QLatin1String("time-pos"))
            updateMember(m_position, v, this, &MpvItem::positionChanged);
        else if (name == QLatin1String("duration"))
            updateMember(m_duration, v, this, &MpvItem::durationChanged);
        else if (name == QLatin1String("volume"))
            updateMember(m_volume, v, this, &MpvItem::volumeChanged);
        else if (name == QLatin1String("speed"))
            updateMember(m_speed, v, this, &MpvItem::speedChanged);
    } else if (prop->format == MPV_FORMAT_FLAG) {
        const bool v = *static_cast<int *>(prop->data) != 0;
        if (name == QLatin1String("pause"))
            updateMember(m_paused, v, this, &MpvItem::pausedChanged);
        else if (name == QLatin1String("mute"))
            updateMember(m_muted, v, this, &MpvItem::mutedChanged);
        else if (name == QLatin1String("idle-active"))
            updateMember(m_idleActive, v, this, &MpvItem::idleActiveChanged);
        else if (name == QLatin1String("eof-reached"))
            updateMember(m_eofReached, v, this, &MpvItem::eofReachedChanged);
        else if (name == QLatin1String("seeking"))
            updateMember(m_seeking, v, this, &MpvItem::seekingChanged);
        else if (name == QLatin1String("paused-for-cache"))
            updateMember(m_pausedForCache, v, this, &MpvItem::pausedForCacheChanged);
        else if (name == QLatin1String("sub-visibility"))
            updateMember(m_subVisibility, v, this, &MpvItem::subVisibilityChanged);
    } else if (prop->format == MPV_FORMAT_INT64) {
        const qint64 v = *static_cast<int64_t *>(prop->data);
        if (name == QLatin1String("playlist-count"))
            updateMember(m_playlistCount, v, this, &MpvItem::playlistCountChanged);
        else if (name == QLatin1String("playlist-pos"))
            updateMember(m_playlistPos, v, this, &MpvItem::playlistPosChanged);
        else if (name == QLatin1String("cache-buffering-state"))
            updateMember(m_cacheBufferingState, static_cast<int>(v), this, &MpvItem::cacheBufferingStateChanged);
        else if (name == QLatin1String("aid"))
            updateMember(m_audioId, static_cast<int>(v), this, &MpvItem::audioIdChanged);
        else if (name == QLatin1String("sid"))
            updateMember(m_subtitleId, static_cast<int>(v), this, &MpvItem::subtitleIdChanged);
    } else if (prop->format == MPV_FORMAT_STRING) {
        // event_property->data for MPV_FORMAT_STRING is a char*, i.e. the data
        // pointer itself is a char**. See "remarks for MPV_FORMAT_STRING".
        const char *str = prop->data ? *static_cast<char *const *>(prop->data) : nullptr;
        const QString v = str ? QString::fromUtf8(str) : QString();
        if (name == QLatin1String("media-title"))
            updateMember(m_mediaTitle, v, this, &MpvItem::mediaTitleChanged);
        else if (name == QLatin1String("path"))
            updateMember(m_path, v, this, &MpvItem::pathChanged);
        else if (name == QLatin1String("loop-file"))
            updateMember(m_loopFile, v, this, &MpvItem::loopFileChanged);
        else if (name == QLatin1String("loop-playlist"))
            updateMember(m_loopPlaylist, v, this, &MpvItem::loopPlaylistChanged);
        else if (name == QLatin1String("hwdec-current"))
            updateMember(m_hwdecCurrent, v, this, &MpvItem::hwdecCurrentChanged);
        else if (name == QLatin1String("hwdec"))
            updateMember(m_hwdecConfigured, v, this, &MpvItem::hwdecConfiguredChanged);
    }
}

// ---- commands ---------------------------------------------------------------

void MpvItem::resizeWindow(int w, int h) {
    if (auto *win = window())
        win->resize(w, h);
}

void MpvItem::command(const QVariantList &args) {
    if (!m_mpv || args.isEmpty())
        return;
    NodeStorage storage;
    QList<mpv_node> argv(args.size());
    for (int i = 0; i < args.size(); ++i)
        variantToNode(args.at(i), argv.data() + i, &storage);
    mpv_node_list list{static_cast<int>(args.size()), argv.data(), nullptr};
    mpv_node array;
    array.format = MPV_FORMAT_NODE_ARRAY;
    array.u.list = &list;
    mpv_command_node(m_mpv, &array, nullptr);
}

void MpvItem::setMpvProperty(const QString &name, const QVariant &value) {
    if (!m_mpv)
        return;
    NodeStorage storage;
    mpv_node node;
    variantToNode(value, &node, &storage);
    mpv_set_property(m_mpv, name.toUtf8().constData(), MPV_FORMAT_NODE, &node);
}

QVariant MpvItem::getMpvProperty(const QString &name) const {
    if (!m_mpv)
        return {};
    mpv_node node;
    if (mpv_get_property(m_mpv, name.toUtf8().constData(), MPV_FORMAT_NODE, &node) < 0)
        return {};
    const QVariant value = nodeToVariant(&node);
    mpv_free_node_contents(&node);
    return value;
}

void MpvItem::open(const QString &url) {
    m_pendingPlaylistPrevEntryId = -1;
    if (!m_ctxReady.load() || m_openQueueActive) {
        m_openQueueActive = true;
        m_pendingOpens.append({url, false});
        return;
    }
    command({QStringLiteral("loadfile"), url});
}

void MpvItem::openAppend(const QString &url) {
    if (!m_ctxReady.load() || m_openQueueActive) {
        m_openQueueActive = true;
        m_pendingOpens.append({url, true});
        return;
    }
    command({QStringLiteral("loadfile"), url, QStringLiteral("append-play")});
}
void MpvItem::togglePause() { command({QStringLiteral("cycle"), QStringLiteral("pause")}); }
void MpvItem::stop() { command({QStringLiteral("stop")}); }
void MpvItem::seekRelative(double seconds) { command({QStringLiteral("seek"), seconds, QStringLiteral("relative")}); }
void MpvItem::seekAbsolute(double seconds) { command({QStringLiteral("seek"), seconds, QStringLiteral("absolute")}); }
void MpvItem::seekPercent(double percent) { command({QStringLiteral("seek"), percent, QStringLiteral("absolute-percent")}); }
void MpvItem::frameStep() { command({QStringLiteral("frame-step")}); }
void MpvItem::frameBackStep() { command({QStringLiteral("frame-back-step")}); }

qint64 MpvItem::playlistEntryId(qint64 index) const {
    if (index < 0 || index >= m_playlist.size())
        return -1;
    return m_playlist.at(index).toMap().value(QStringLiteral("id")).toLongLong();
}

qint64 MpvItem::playlistEntryIndex(qint64 id) const {
    for (qint64 index = 0; index < m_playlist.size(); ++index) {
        if (playlistEntryId(index) == id)
            return index;
    }
    return -1;
}

bool MpvItem::playlistEntryFailed(qint64 index) const {
    const qint64 id = playlistEntryId(index);
    return id > 0 && m_failedPlaylistEntries.contains(id);
}

qint64 MpvItem::playlistStepIndex(qint64 pos, int direction) const {
    const qint64 count = m_playlist.size();
    if (pos < 0 || count <= 0)
        return -1;
    qint64 index = pos + direction;
    if (m_loopPlaylist == QLatin1String("inf")) {
        index %= count;
        if (index < 0)
            index += count;
        return index;
    }
    return index >= 0 && index < count ? index : -1;
}

qint64 MpvItem::playlistStepTarget(qint64 pos, int direction) const {
    qint64 index = pos;
    for (qint64 step = 1; step < m_playlist.size(); ++step) {
        index = playlistStepIndex(index, direction);
        if (index < 0 || index == pos)
            return -1;
        if (!playlistEntryFailed(index))
            return index;
    }
    return -1;
}

void MpvItem::continuePlaylistPrev(qint64 failedId) {
    m_pendingPlaylistPrevEntryId = -1;
    const qint64 failedIndex = playlistEntryIndex(failedId);
    if (failedIndex < 0)
        return;
    const qint64 target = playlistStepTarget(failedIndex, -1);
    if (target < 0)
        return;
    const qint64 targetId = playlistEntryId(target);
    if (targetId < 0)
        return;
    m_pendingPlaylistPrevEntryId = targetId;
    command({QStringLiteral("playlist-play-index"), target});
}

void MpvItem::playlistStep(int direction) {
    bool posOk = false;
    const qint64 directPos = getMpvProperty(QStringLiteral("playlist-pos")).toLongLong(&posOk);
    const qint64 pos = posOk ? directPos : m_playlistPos;
    const qint64 first = playlistStepIndex(pos, direction);
    const qint64 target = playlistStepTarget(pos, direction);

    if (target >= 0) {
        m_pendingPlaylistPrevEntryId = direction < 0 ? playlistEntryId(target) : -1;
        if (target != first) {
            command({QStringLiteral("playlist-play-index"), target});
        } else {
            command({direction > 0 ? QStringLiteral("playlist-next") : QStringLiteral("playlist-prev")});
        }
        return;
    }

    m_pendingPlaylistPrevEntryId = -1;
    // Every entry in this direction failed: stay where we are instead of
    // bouncing back here through the next broken entry.
    if (first >= 0 && m_playlist.size() > 1)
        return;
    command({direction > 0 ? QStringLiteral("playlist-next") : QStringLiteral("playlist-prev")});
}

void MpvItem::playlistNext() { playlistStep(1); }
void MpvItem::playlistPrev() { playlistStep(-1); }
void MpvItem::playlistPlayIndex(qint64 index) {
    m_pendingPlaylistPrevEntryId = -1;
    setMpvProperty(QStringLiteral("playlist-pos"), index);
}
void MpvItem::playlistRemove(qint64 index) { command({QStringLiteral("playlist-remove"), index}); }
void MpvItem::playlistClear() {
    m_pendingPlaylistPrevEntryId = -1;
    command({QStringLiteral("playlist-clear")});
}
void MpvItem::playlistMove(qint64 from, qint64 to) { command({QStringLiteral("playlist-move"), from, to}); }
void MpvItem::cycleAudio() { command({QStringLiteral("cycle"), QStringLiteral("aid")}); }
void MpvItem::cycleSubtitle() { command({QStringLiteral("cycle"), QStringLiteral("sid")}); }
void MpvItem::cycleSubVisibility() { command({QStringLiteral("cycle"), QStringLiteral("sub-visibility")}); }
void MpvItem::setAudioId(int id) { setMpvProperty(QStringLiteral("aid"), id); }
void MpvItem::setSubtitleId(int id) { setMpvProperty(QStringLiteral("sid"), id); }
// "volume" is mpv's internal softvol: it scales the decoded audio without
// touching the mixer's per-stream volume (ao-volume), so the two stay
// independent.
void MpvItem::setVolume(double volume) { setMpvProperty(QStringLiteral("volume"), volume); }
void MpvItem::setMuted(bool muted) { setMpvProperty(QStringLiteral("mute"), muted); }
void MpvItem::setPaused(bool paused) { setMpvProperty(QStringLiteral("pause"), paused); }
void MpvItem::setSpeed(double speed) { setMpvProperty(QStringLiteral("speed"), speed); }
// mpv's "shuffle" property is a dead flag (mpv 0.40: doesn't reorder the
// playlist or affect playlist-next). playlist-shuffle/-unshuffle are real
// commands that physically reorder/restore the playlist.
void MpvItem::setShuffle(bool shuffle) {
    command({shuffle ? QStringLiteral("playlist-shuffle") : QStringLiteral("playlist-unshuffle")});
    if (m_shuffle != shuffle) {
        m_shuffle = shuffle;
        emit shuffleChanged();
    }
}
void MpvItem::screenshot() { command({QStringLiteral("screenshot")}); }

void MpvItem::setLoop(const QString &mode) {
    if (mode == QLatin1String("file")) {
        setMpvProperty(QStringLiteral("loop-file"), QStringLiteral("inf"));
        setMpvProperty(QStringLiteral("loop-playlist"), QStringLiteral("no"));
    } else if (mode == QLatin1String("playlist")) {
        setMpvProperty(QStringLiteral("loop-playlist"), QStringLiteral("inf"));
        setMpvProperty(QStringLiteral("loop-file"), QStringLiteral("no"));
    } else {
        setMpvProperty(QStringLiteral("loop-file"), QStringLiteral("no"));
        setMpvProperty(QStringLiteral("loop-playlist"), QStringLiteral("no"));
    }
}
