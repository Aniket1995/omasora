#pragma once

#include <QObject>
#include <QVariantList>
#include <QVariantMap>

#include "librarymanager.h"
#include "youtubeclient.h"

class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(int tabIndex READ tabIndex WRITE setTabIndex NOTIFY tabIndexChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
    Q_PROPERTY(QVariantList localItems READ localItems NOTIFY localItemsChanged)
    Q_PROPERTY(int localCount READ localCount NOTIFY localItemsChanged)
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchResultsChanged)
    Q_PROPERTY(QString activeVideoPath READ activeVideoPath NOTIFY activeVideoChanged)
    Q_PROPERTY(QVariantMap selectedItem READ selectedItem NOTIFY selectedItemChanged)
    Q_PROPERTY(QString previewVideoUrl READ previewVideoUrl NOTIFY previewVideoUrlChanged)
    Q_PROPERTY(bool previewActive READ previewActive NOTIFY previewVideoUrlChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY busyChanged)
    Q_PROPERTY(bool resolvingPreview READ resolvingPreview NOTIFY busyChanged)
    Q_PROPERTY(bool downloading READ downloading NOTIFY busyChanged)
    Q_PROPERTY(double downloadProgress READ downloadProgress NOTIFY downloadProgressChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY statusChanged)

public:
    explicit Backend(QString videosDir = {}, QString thumbsDir = {},
                     QString stateDir = {}, WallTools tools = {},
                     QObject *parent = nullptr);

    int tabIndex() const { return m_tabIndex; }
    void setTabIndex(int index);

    QString searchQuery() const { return m_searchQuery; }
    void setSearchQuery(const QString &query);

    QVariantList localItems() const;
    int localCount() const { return m_library.items().size(); }
    QVariantList searchResults() const { return m_searchResults; }
    QString activeVideoPath() const { return m_library.activeVideoPath(); }
    QVariantMap selectedItem() const { return m_selectedItem; }
    QString previewVideoUrl() const { return m_previewVideoUrl; }
    bool previewActive() const { return !m_previewVideoUrl.isEmpty(); }
    bool searching() const { return m_searching; }
    bool resolvingPreview() const { return m_resolvingPreview; }
    bool downloading() const { return m_downloading; }
    double downloadProgress() const { return m_downloadProgress; }
    QString statusMessage() const { return m_statusMessage; }
    QString errorMessage() const { return m_errorMessage; }

    Q_INVOKABLE void refreshLibrary();
    Q_INVOKABLE void selectItem(const QVariantMap &item);
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void trySelected();
    Q_INVOKABLE void stopPreview();
    Q_INVOKABLE void downloadSelected(bool applyAfter = true);
    Q_INVOKABLE void applySelected();
    Q_INVOKABLE void previewOnLockScreen();
    Q_INVOKABLE void deleteSelected();
    Q_INVOKABLE void clearLockVideo();
    Q_INVOKABLE void cancelWork();

    LibraryManager *library() { return &m_library; }
    YouTubeClient *youtube() { return &m_youtube; }

signals:
    void tabIndexChanged();
    void searchQueryChanged();
    void localItemsChanged();
    void searchResultsChanged();
    void activeVideoChanged();
    void selectedItemChanged();
    void previewVideoUrlChanged();
    void busyChanged();
    void downloadProgressChanged();
    void statusChanged();

private:
    void setStatus(const QString &status, const QString &error = {});
    void syncSearchDownloadFlags();
    void selectFirstIfNeeded();

    LibraryManager m_library;
    YouTubeClient m_youtube;
    int m_tabIndex = 0;
    QString m_searchQuery;
    QVariantList m_searchResults;
    QVariantMap m_selectedItem;
    QString m_previewVideoUrl;
    bool m_searching = false;
    bool m_resolvingPreview = false;
    bool m_downloading = false;
    bool m_applyAfterDownload = true;
    double m_downloadProgress = 0.0;
    QString m_statusMessage;
    QString m_errorMessage;
};
