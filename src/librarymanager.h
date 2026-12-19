#pragma once

#include <QObject>
#include <QProcess>
#include <QQueue>
#include <QSet>
#include <QVariantList>

struct WallTools {
    QString ffmpeg = QStringLiteral("ffmpeg");
    QString ffprobe = QStringLiteral("ffprobe");
    QString ytdlp = QStringLiteral("yt-dlp");
    QString omarchyShell = QStringLiteral("omarchy-shell");
    QString omarchyBgSet = QStringLiteral("omarchy-theme-bg-set");
};

class LibraryManager : public QObject {
    Q_OBJECT

public:
    explicit LibraryManager(QString videosDir = {}, QString thumbsDir = {},
                            QString stateDir = {}, WallTools tools = {},
                            QObject *parent = nullptr);
    ~LibraryManager() override;

    QString videosDir() const { return m_videosDir; }
    QString thumbsDir() const { return m_thumbsDir; }
    QString stateDir() const { return m_stateDir; }
    QString activeVideoPath() const { return m_activeVideoPath; }
    QVariantList items() const { return m_items; }

    void refresh();
    void refreshActiveVideo();
    void rememberTitle(const QString &videoId, const QString &title);
    QString titleForId(const QString &videoId) const;
    bool containsVideoId(const QString &videoId) const;
    QString pathForVideoId(const QString &videoId) const;

    bool deleteVideo(const QString &path, QString *errorOut = nullptr);
    void applyVideo(const QString &path);
    void previewLockScreen();

    static QString extractYouTubeIdFromFilename(const QString &fileName);
    static QString formatSize(qint64 bytes);
    static QString formatDuration(double seconds);

signals:
    void itemsChanged();
    void activeVideoChanged();
    void applied(const QString &path, bool ok, const QString &message);

private:
    void loadMetadataCache();
    void saveMetadataCache() const;
    void enqueueThumbJob(const QString &videoPath, const QString &thumbPath);
    void runNextThumbJob();
    void updateItemThumbnail(const QString &videoPath, const QString &thumbPath, const QString &durationText);

    struct ThumbJob {
        QString videoPath;
        QString thumbPath;
    };

    QString m_videosDir;
    QString m_thumbsDir;
    QString m_stateDir;
    WallTools m_tools;
    QString m_activeVideoPath;
    QVariantList m_items;
    QVariantMap m_titleCache;

    QQueue<ThumbJob> m_thumbQueue;
    QSet<QString> m_queuedPaths;
    QProcess *m_thumbProc = nullptr;
    QProcess *m_probeProc = nullptr;
    QProcess *m_activeProc = nullptr;
    QProcess *m_applyProc = nullptr;
    ThumbJob m_currentJob;
    QString m_pendingDuration;
};
