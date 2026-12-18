#pragma once

#include <mpv/client.h>
#include <mpv/render.h>
#include <mpv/render_gl.h>

#include <atomic>

#include <QHash>
#include <QMutex>
#include <QQuickFramebufferObject>
#include <QSet>
#include <QVariant>
#include <QVariantMap>

class MpvRenderer;

// MpvItem renders mpv video into the Qt Quick scene graph through
// QQuickFramebufferObject + mpv_render_context (OpenGL). It owns the
// mpv_handle; all control from QML goes through Q_INVOKABLE methods and
// all state flows back through Q_PROPERTYs fed by mpv_observe_property.
class MpvItem : public QQuickFramebufferObject {
    Q_OBJECT

    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    Q_PROPERTY(double volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY mutedChanged)
    Q_PROPERTY(double speed READ speed NOTIFY speedChanged)
    Q_PROPERTY(QString mediaTitle READ mediaTitle NOTIFY mediaTitleChanged)
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(bool idleActive READ idleActive NOTIFY idleActiveChanged)
    Q_PROPERTY(bool eofReached READ eofReached NOTIFY eofReachedChanged)
    Q_PROPERTY(bool seeking READ seeking NOTIFY seekingChanged)
    Q_PROPERTY(bool pausedForCache READ pausedForCache NOTIFY pausedForCacheChanged)
    Q_PROPERTY(int cacheBufferingState READ cacheBufferingState NOTIFY cacheBufferingStateChanged)
    Q_PROPERTY(qint64 playlistCount READ playlistCount NOTIFY playlistCountChanged)
    Q_PROPERTY(qint64 playlistPos READ playlistPos NOTIFY playlistPosChanged)
    Q_PROPERTY(QVariantList playlist READ playlist NOTIFY playlistChanged)
    Q_PROPERTY(QVariantList trackList READ trackList NOTIFY trackListChanged)
    Q_PROPERTY(QVariantMap metadata READ metadata NOTIFY metadataChanged)
    Q_PROPERTY(QVariantMap videoParams READ videoParams NOTIFY videoParamsChanged)
    Q_PROPERTY(QString loopFile READ loopFile NOTIFY loopFileChanged)
    Q_PROPERTY(QString loopPlaylist READ loopPlaylist NOTIFY loopPlaylistChanged)
    Q_PROPERTY(bool shuffle READ shuffle NOTIFY shuffleChanged)
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY hasVideoChanged)
    Q_PROPERTY(int audioId READ audioId NOTIFY audioIdChanged)
    Q_PROPERTY(int subtitleId READ subtitleId NOTIFY subtitleIdChanged)
    Q_PROPERTY(bool subVisibility READ subVisibility NOTIFY subVisibilityChanged)
    Q_PROPERTY(QString hwdecCurrent READ hwdecCurrent NOTIFY hwdecCurrentChanged)
    Q_PROPERTY(QString hwdecConfigured READ hwdecConfigured NOTIFY hwdecConfiguredChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    explicit MpvItem(QQuickItem *parent = nullptr);
    ~MpvItem() override;

    Renderer *createRenderer() const override;

    Q_INVOKABLE void open(const QString &url);
    Q_INVOKABLE void openAppend(const QString &url);
    Q_INVOKABLE void togglePause();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void seekRelative(double seconds);
    Q_INVOKABLE void seekAbsolute(double seconds);
    Q_INVOKABLE void seekPercent(double percent);
    Q_INVOKABLE void frameStep();
    Q_INVOKABLE void frameBackStep();
    Q_INVOKABLE void playlistNext();
    Q_INVOKABLE void playlistPrev();
    Q_INVOKABLE void playlistPlayIndex(qint64 index);
    Q_INVOKABLE void playlistRemove(qint64 index);
    Q_INVOKABLE void playlistClear();
    Q_INVOKABLE void playlistMove(qint64 from, qint64 to);
    Q_INVOKABLE void cycleAudio();
    Q_INVOKABLE void cycleSubtitle();
    Q_INVOKABLE void cycleSubVisibility();
    Q_INVOKABLE void setAudioId(int id);
    Q_INVOKABLE void setSubtitleId(int id);
    Q_INVOKABLE void setVolume(double volume);
    Q_INVOKABLE void setMuted(bool muted);
    Q_INVOKABLE void setPaused(bool paused);
    Q_INVOKABLE void setSpeed(double speed);
    Q_INVOKABLE void setLoop(const QString &mode); // "no" | "file" | "playlist"
    Q_INVOKABLE void setShuffle(bool shuffle);
    Q_INVOKABLE void screenshot();
    // Resizes the backing window directly. Quickshell's ProxyFloatingWindow
    // ignores size changes once visible, so aspect-fitting goes around the
    // proxy and straight to the QWindow.
    Q_INVOKABLE void resizeWindow(int w, int h);

    // Generic escape hatches for anything not wrapped above.
    Q_INVOKABLE void command(const QVariantList &args);
    Q_INVOKABLE void setMpvProperty(const QString &name, const QVariant &value);
    Q_INVOKABLE QVariant getMpvProperty(const QString &name) const;

    double position() const { return m_position; }
    double duration() const { return m_duration; }
    bool paused() const { return m_paused; }
    double volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    double speed() const { return m_speed; }
    QString mediaTitle() const { return m_mediaTitle; }
    QString path() const { return m_path; }
    bool idleActive() const { return m_idleActive; }
    bool eofReached() const { return m_eofReached; }
    bool seeking() const { return m_seeking; }
    bool pausedForCache() const { return m_pausedForCache; }
    int cacheBufferingState() const { return m_cacheBufferingState; }
    qint64 playlistCount() const { return m_playlistCount; }
    qint64 playlistPos() const { return m_playlistPos; }
    QVariantList playlist() const { return m_playlist; }
    QVariantList trackList() const { return m_trackList; }
    QVariantMap metadata() const { return m_metadata; }
    QVariantMap videoParams() const { return m_videoParams; }
    QString loopFile() const { return m_loopFile; }
    QString loopPlaylist() const { return m_loopPlaylist; }
    bool shuffle() const { return m_shuffle; }
    bool hasVideo() const { return m_hasVideo; }
    int audioId() const { return m_audioId; }
    int subtitleId() const { return m_subtitleId; }
    bool subVisibility() const { return m_subVisibility; }
    QString hwdecCurrent() const { return m_hwdecCurrent; }
    QString hwdecConfigured() const { return m_hwdecConfigured; }
    bool ready() const { return m_ready; }

signals:
    void positionChanged();
    void durationChanged();
    void pausedChanged();
    void volumeChanged();
    void mutedChanged();
    void speedChanged();
    void mediaTitleChanged();
    void pathChanged();
    void idleActiveChanged();
    void eofReachedChanged();
    void seekingChanged();
    void pausedForCacheChanged();
    void cacheBufferingStateChanged();
    void playlistCountChanged();
    void playlistPosChanged();
    void playlistChanged();
    void trackListChanged();
    void metadataChanged();
    void videoParamsChanged();
    void loopFileChanged();
    void loopPlaylistChanged();
    void shuffleChanged();
    void hasVideoChanged();
    void audioIdChanged();
    void subtitleIdChanged();
    void subVisibilityChanged();
    void hwdecCurrentChanged();
    void hwdecConfiguredChanged();
    void readyChanged();

    void fileLoaded();
    void playbackEnded(const QString &reason);
    void mpvLogMessage(const QString &prefix, const QString &level, const QString &text);
    void renderContextReady();

    // Emitted from mpv's wakeup threads; connected queued to update()/dispatch.
    void renderUpdateRequested();
    void eventUpdateRequested();

private slots:
    void dispatchMpvEvents();

private:
    static void wakeupCallback(void *ctx);
    static void renderUpdateCallback(void *ctx);

    friend class MpvRenderer;

    void observe(const char *name, mpv_format format);
    void handlePropertyChange(const mpv_event_property *prop);
    bool loadOption(const char *name, const char *value);
    void playlistStep(int direction);
    qint64 playlistEntryId(qint64 index) const;
    qint64 playlistEntryIndex(qint64 id) const;
    bool playlistEntryFailed(qint64 index) const;
    qint64 playlistStepIndex(qint64 pos, int direction) const;
    qint64 playlistStepTarget(qint64 pos, int direction) const;
    void continuePlaylistPrev(qint64 failedId);

    mpv_handle *m_mpv = nullptr;
    // The render context lives on the item (not the renderer) so ~MpvItem can
    // free it before mpv_terminate_destroy — libmpv aborts otherwise. m_glMutex
    // serializes render-thread render() calls against that teardown.
    mpv_render_context *m_gl = nullptr;
    QMutex m_glMutex;
    QHash<QString, quint64> m_observeIds;
    std::atomic<bool> m_ctxReady{false};
    struct PendingOpen {
        QString url;
        bool append;
    };
    QList<PendingOpen> m_pendingOpens;
    bool m_openQueueActive = false;

    double m_position = 0;
    double m_duration = 0;
    bool m_paused = true;
    double m_volume = 100;
    bool m_muted = false;
    double m_speed = 1;
    QString m_mediaTitle;
    QString m_path;
    bool m_idleActive = true;
    bool m_eofReached = false;
    bool m_seeking = false;
    bool m_pausedForCache = false;
    int m_cacheBufferingState = -1;
    qint64 m_playlistCount = 0;
    qint64 m_playlistPos = -1;
    QVariantList m_playlist;
    QSet<qint64> m_failedPlaylistEntries;
    qint64 m_pendingPlaylistPrevEntryId = -1;
    QVariantList m_trackList;
    QVariantMap m_metadata;
    QVariantMap m_videoParams;
    QString m_loopFile = QStringLiteral("no");
    QString m_loopPlaylist = QStringLiteral("no");
    bool m_shuffle = false;
    bool m_hasVideo = false;
    int m_audioId = 0;
    int m_subtitleId = 0;
    bool m_subVisibility = true;
    QString m_hwdecCurrent;
    QString m_hwdecConfigured;
    bool m_ready = false;
};
