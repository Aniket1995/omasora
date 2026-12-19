#pragma once

#include <QEventLoopLocker>
#include <QObject>
#include <QProcess>
#include <QVariantList>

#include "librarymanager.h"

class YouTubeClient : public QObject {
    Q_OBJECT

public:
    explicit YouTubeClient(QString videosDir, WallTools tools = {}, QObject *parent = nullptr);
    ~YouTubeClient() override;

    bool isSearching() const { return m_searchProc && m_searchProc->state() != QProcess::NotRunning; }
    bool isResolving() const { return m_streamProc && m_streamProc->state() != QProcess::NotRunning; }
    bool isDownloading() const { return m_downloadProc && m_downloadProc->state() != QProcess::NotRunning; }

    void search(const QString &queryOrUrl);
    void resolveStreamUrl(const QString &url);
    void download(const QString &url, const QString &videoId, const QString &title);
    void cancelAll();

    static bool looksLikeYouTubeUrl(const QString &input);
    static QVariantList parseSearchJsonLines(const QByteArray &raw);

signals:
    void searchFinished(const QVariantList &results, bool ok, const QString &error);
    void streamResolved(const QString &pageUrl, const QString &streamUrl, bool ok, const QString &error);
    void downloadProgress(double progress, const QString &stage);
    void downloadFinished(const QString &videoId, const QString &title, const QString &localPath, bool ok, const QString &error);

private:
    void startEncodeStep(const QString &tmpDir, const QString &rawFile, const QString &outFile,
                         const QString &videoId, const QString &title);
    void releaseDownloadLocker();

    QString m_videosDir;
    WallTools m_tools;
    QProcess *m_searchProc = nullptr;
    QProcess *m_streamProc = nullptr;
    QProcess *m_downloadProc = nullptr;
    std::unique_ptr<QEventLoopLocker> m_locker;
    bool m_cancelling = false;
};
