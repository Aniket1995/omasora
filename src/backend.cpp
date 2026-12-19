#include "backend.h"

#include <QUrl>

Backend::Backend(QString videosDir, QString thumbsDir, QString stateDir, WallTools tools, QObject *parent)
    : QObject(parent)
    , m_library(std::move(videosDir), std::move(thumbsDir), std::move(stateDir), tools, this)
    , m_youtube(m_library.videosDir(), tools, this) {

    connect(&m_library, &LibraryManager::itemsChanged, this, [this]() {
        syncSearchDownloadFlags();
        if (!m_selectedItem.isEmpty() && m_selectedItem.value("isLocal").toBool()) {
            const QString selectedPath = m_selectedItem.value("path").toString();
            for (const QVariant &v : m_library.items()) {
                const QVariantMap m = v.toMap();
                if (m.value("path").toString() == selectedPath) {
                    m_selectedItem = m;
                    emit selectedItemChanged();
                    break;
                }
            }
        }
        emit localItemsChanged();
        selectFirstIfNeeded();
    });

    connect(&m_library, &LibraryManager::activeVideoChanged, this, &Backend::activeVideoChanged);

    connect(&m_library, &LibraryManager::applied, this, [this](const QString &, bool ok, const QString &msg) {
        if (ok)
            setStatus(msg);
        else
            setStatus({}, msg);
    });

    connect(&m_youtube, &YouTubeClient::searchFinished, this,
            [this](const QVariantList &results, bool ok, const QString &error) {
        m_searching = false;
        emit busyChanged();
        if (!ok) {
            setStatus({}, error);
            return;
        }
        m_searchResults = results;
        syncSearchDownloadFlags();
        emit searchResultsChanged();
        if (!m_searchResults.isEmpty()) {
            selectItem(m_searchResults.first().toMap());
            setStatus(tr("%Ln results", "", m_searchResults.size()));
        } else {
            setStatus(tr("No matching videos found"));
        }
    });

    connect(&m_youtube, &YouTubeClient::streamResolved, this,
            [this](const QString &pageUrl, const QString &streamUrl, bool ok, const QString &error) {
        m_resolvingPreview = false;
        emit busyChanged();
        if (!ok) {
            setStatus({}, error);
            return;
        }
        if (m_selectedItem.value("pageUrl").toString() == pageUrl || m_selectedItem.value("isLocal").toBool() == false) {
            m_previewVideoUrl = streamUrl;
            emit previewVideoUrlChanged();
            setStatus(tr("Streaming preview"));
        }
    });

    connect(&m_youtube, &YouTubeClient::downloadProgress, this, [this](double progress, const QString &stage) {
        m_downloadProgress = progress;
        emit downloadProgressChanged();
        setStatus(stage);
    });

    connect(&m_youtube, &YouTubeClient::downloadFinished, this,
            [this](const QString &videoId, const QString &title, const QString &localPath, bool ok, const QString &error) {
        m_downloading = false;
        m_downloadProgress = ok ? 1.0 : 0.0;
        emit busyChanged();
        emit downloadProgressChanged();
        if (!ok) {
            setStatus({}, error);
            return;
        }
        m_library.rememberTitle(videoId, title);
        m_library.refresh();
        for (const QVariant &v : m_library.items()) {
            const QVariantMap m = v.toMap();
            if (m.value("path").toString() == localPath) {
                selectItem(m);
                break;
            }
        }
        if (m_applyAfterDownload)
            m_library.applyVideo(localPath);
        else
            setStatus(tr("Downloaded to library"));
    });

    m_library.refresh();
}

void Backend::setTabIndex(int index) {
    const int clamped = qBound(0, index, 1);
    if (m_tabIndex == clamped)
        return;
    m_tabIndex = clamped;
    emit tabIndexChanged();
    const QVariantList visible = clamped == 0 ? localItems() : m_searchResults;
    if (!visible.isEmpty())
        selectItem(visible.first().toMap());
}

void Backend::setSearchQuery(const QString &query) {
    if (m_searchQuery == query)
        return;
    m_searchQuery = query;
    emit searchQueryChanged();
    if (m_tabIndex == 0)
        emit localItemsChanged();
}

QVariantList Backend::localItems() const {
    const QVariantList all = m_library.items();
    const QString needle = m_searchQuery.trimmed();
    if (m_tabIndex != 0 || needle.isEmpty() || YouTubeClient::looksLikeYouTubeUrl(needle))
        return all;
    QVariantList filtered;
    for (const QVariant &v : all) {
        const QVariantMap m = v.toMap();
        if (m.value("title").toString().contains(needle, Qt::CaseInsensitive)
            || m.value("fileName").toString().contains(needle, Qt::CaseInsensitive)) {
            filtered.append(m);
        }
    }
    return filtered;
}

void Backend::refreshLibrary() {
    m_library.refresh();
}

void Backend::selectItem(const QVariantMap &item) {
    m_selectedItem = item;
    stopPreview();
    emit selectedItemChanged();
}

void Backend::search(const QString &query) {
    const QString trimmed = query.trimmed();
    setSearchQuery(trimmed);
    if (trimmed.isEmpty())
        return;
    setTabIndex(1);
    m_searching = true;
    emit busyChanged();
    setStatus(YouTubeClient::looksLikeYouTubeUrl(trimmed) ? tr("Inspecting YouTube link…") : tr("Searching YouTube…"));
    m_youtube.search(trimmed);
}

void Backend::trySelected() {
    if (m_selectedItem.isEmpty())
        return;
    if (m_selectedItem.value("isLocal").toBool()) {
        m_previewVideoUrl = m_selectedItem.value("videoUrl").toString();
        emit previewVideoUrlChanged();
        setStatus(tr("Previewing wallpaper"));
        return;
    }
    const QString localPath = m_library.pathForVideoId(m_selectedItem.value("videoId").toString());
    if (!localPath.isEmpty()) {
        m_previewVideoUrl = QUrl::fromLocalFile(localPath).toString();
        emit previewVideoUrlChanged();
        setStatus(tr("Previewing cached wallpaper"));
        return;
    }
    const QString pageUrl = m_selectedItem.value("pageUrl").toString();
    if (pageUrl.isEmpty())
        return;
    m_resolvingPreview = true;
    emit busyChanged();
    setStatus(tr("Loading stream preview…"));
    m_youtube.resolveStreamUrl(pageUrl);
}

void Backend::stopPreview() {
    if (m_previewVideoUrl.isEmpty())
        return;
    m_previewVideoUrl.clear();
    emit previewVideoUrlChanged();
}

void Backend::downloadSelected(bool applyAfter) {
    if (m_selectedItem.isEmpty() || m_downloading)
        return;
    if (m_selectedItem.value("isLocal").toBool()) {
        if (applyAfter)
            applySelected();
        return;
    }
    const QString videoId = m_selectedItem.value("videoId").toString();
    const QString existing = m_library.pathForVideoId(videoId);
    if (!existing.isEmpty()) {
        if (applyAfter)
            m_library.applyVideo(existing);
        return;
    }
    m_applyAfterDownload = applyAfter;
    m_downloading = true;
    m_downloadProgress = 0.0;
    emit busyChanged();
    emit downloadProgressChanged();
    m_youtube.download(m_selectedItem.value("pageUrl").toString(),
                       videoId,
                       m_selectedItem.value("title").toString());
}

void Backend::applySelected() {
    if (m_selectedItem.isEmpty())
        return;
    if (m_selectedItem.value("isLocal").toBool()) {
        m_library.applyVideo(m_selectedItem.value("path").toString());
        return;
    }
    const QString existing = m_library.pathForVideoId(m_selectedItem.value("videoId").toString());
    if (!existing.isEmpty()) {
        m_library.applyVideo(existing);
        return;
    }
    downloadSelected(true);
}

void Backend::previewOnLockScreen() {
    m_library.previewLockScreen();
}

void Backend::deleteSelected() {
    if (m_selectedItem.isEmpty() || !m_selectedItem.value("isLocal").toBool())
        return;
    stopPreview();
    QString err;
    const QString path = m_selectedItem.value("path").toString();
    if (!m_library.deleteVideo(path, &err)) {
        setStatus({}, err);
        return;
    }
    m_selectedItem.clear();
    emit selectedItemChanged();
    selectFirstIfNeeded();
    setStatus(tr("Deleted wallpaper"));
}

void Backend::clearLockVideo() {
    stopPreview();
    m_library.applyVideo(QString());
}

void Backend::cancelWork() {
    m_youtube.cancelAll();
    m_searching = false;
    m_resolvingPreview = false;
    m_downloading = false;
    m_downloadProgress = 0.0;
    emit busyChanged();
    emit downloadProgressChanged();
    setStatus(tr("Cancelled"));
}

void Backend::setStatus(const QString &status, const QString &error) {
    m_statusMessage = status;
    m_errorMessage = error;
    emit statusChanged();
}

void Backend::syncSearchDownloadFlags() {
    if (m_searchResults.isEmpty())
        return;
    for (int i = 0; i < m_searchResults.size(); ++i) {
        QVariantMap map = m_searchResults[i].toMap();
        const QString localPath = m_library.pathForVideoId(map.value("videoId").toString());
        map.insert("downloaded", !localPath.isEmpty());
        map.insert("localPath", localPath);
        m_searchResults[i] = map;
    }
    emit searchResultsChanged();
}

void Backend::selectFirstIfNeeded() {
    if (!m_selectedItem.isEmpty())
        return;
    const QVariantList items = m_library.items();
    if (!items.isEmpty()) {
        // Prefer selecting the currently active lock screen video on launch.
        const QString active = m_library.activeVideoPath();
        for (const QVariant &v : items) {
            const QVariantMap m = v.toMap();
            if (!active.isEmpty() && m.value("path").toString() == active) {
                selectItem(m);
                return;
            }
        }
        selectItem(items.first().toMap());
    }
}
