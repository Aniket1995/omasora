#include "librarymanager.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

namespace {

QString defaultVideosDir() {
    return QDir::homePath() + "/.config/omarchy/lock-videos";
}

QString defaultThumbsDir() {
    const QString cache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    return (cache.isEmpty() ? QDir::homePath() + "/.cache/wallreel" : cache) + "/thumbs";
}

QString defaultStateDir() {
    return QDir::homePath() + "/.local/state/omarchy";
}

QString prettyStem(const QString &stem) {
    QString label = stem;
    label.replace('-', ' ').replace('_', ' ');
    return label.simplified();
}

} // namespace

LibraryManager::LibraryManager(QString videosDir, QString thumbsDir, QString stateDir,
                               WallTools tools, QObject *parent)
    : QObject(parent)
    , m_videosDir(videosDir.isEmpty() ? defaultVideosDir() : std::move(videosDir))
    , m_thumbsDir(thumbsDir.isEmpty() ? defaultThumbsDir() : std::move(thumbsDir))
    , m_stateDir(stateDir.isEmpty() ? defaultStateDir() : std::move(stateDir))
    , m_tools(std::move(tools)) {
    QDir().mkpath(m_videosDir);
    QDir().mkpath(m_thumbsDir);
    QDir().mkpath(m_stateDir);
    loadMetadataCache();
}

LibraryManager::~LibraryManager() {
    for (QProcess *proc : {m_thumbProc, m_probeProc, m_activeProc, m_applyProc}) {
        if (proc && proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(500);
        }
    }
}

QString LibraryManager::extractYouTubeIdFromFilename(const QString &fileName) {
    static const QRegularExpression rx(QStringLiteral("^yt-([A-Za-z0-9_-]{6,})\\.[A-Za-z0-9]+$"));
    const auto match = rx.match(fileName);
    return match.hasMatch() ? match.captured(1) : QString();
}

QString LibraryManager::formatSize(qint64 bytes) {
    if (bytes < 1024)
        return QString::number(bytes) + " B";
    const double mb = static_cast<double>(bytes) / (1024.0 * 1024.0);
    if (mb < 1024.0)
        return QString::number(mb, 'f', mb >= 100.0 ? 0 : 1) + " MB";
    return QString::number(mb / 1024.0, 'f', 2) + " GB";
}

QString LibraryManager::formatDuration(double seconds) {
    if (seconds <= 0.0)
        return {};
    const int total = static_cast<int>(seconds + 0.5);
    const int h = total / 3600;
    const int m = (total % 3600) / 60;
    const int s = total % 60;
    if (h > 0)
        return QStringLiteral("%1:%2:%3").arg(h).arg(m, 2, 10, QLatin1Char('0')).arg(s, 2, 10, QLatin1Char('0'));
    return QStringLiteral("%1:%2").arg(m).arg(s, 2, 10, QLatin1Char('0'));
}

void LibraryManager::loadMetadataCache() {
    QFile f(m_thumbsDir + "/titles.json");
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    m_titleCache = obj.toVariantMap();
}

void LibraryManager::saveMetadataCache() const {
    QSaveFile f(m_thumbsDir + "/titles.json");
    f.setDirectWriteFallback(false);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject::fromVariantMap(m_titleCache)).toJson(QJsonDocument::Compact));
    f.commit();
}

void LibraryManager::rememberTitle(const QString &videoId, const QString &title) {
    if (videoId.isEmpty() || title.isEmpty())
        return;
    m_titleCache.insert(videoId, title);
    saveMetadataCache();
}

QString LibraryManager::titleForId(const QString &videoId) const {
    return m_titleCache.value(videoId).toString();
}

bool LibraryManager::containsVideoId(const QString &videoId) const {
    return !pathForVideoId(videoId).isEmpty();
}

QString LibraryManager::pathForVideoId(const QString &videoId) const {
    if (videoId.isEmpty())
        return {};
    for (const QVariant &v : m_items) {
        const QVariantMap map = v.toMap();
        if (map.value("videoId").toString() == videoId)
            return map.value("path").toString();
    }
    return {};
}

void LibraryManager::refresh() {
    QDir dir(m_videosDir);
    const QStringList filters{"*.mp4", "*.webm", "*.mkv", "*.mov"};
    const QFileInfoList entries = dir.entryInfoList(filters, QDir::Files | QDir::Readable, QDir::Time);

    QVariantList next;
    for (const QFileInfo &info : entries) {
        const QString fileName = info.fileName();
        const QString videoPath = info.absoluteFilePath();
        const QString ytId = extractYouTubeIdFromFilename(fileName);
        const QString cachedTitle = titleForId(ytId);
        const QString title = !cachedTitle.isEmpty()
            ? cachedTitle
            : (!ytId.isEmpty() ? QStringLiteral("YouTube ") + ytId : prettyStem(info.completeBaseName()));

        const QString thumbPath = m_thumbsDir + "/" + info.completeBaseName() + ".jpg";
        const bool hasThumb = QFileInfo::exists(thumbPath);
        if (!hasThumb)
            enqueueThumbJob(videoPath, thumbPath);

        QVariantMap item;
        item.insert("id", ytId.isEmpty() ? info.completeBaseName() : ytId);
        item.insert("videoId", ytId);
        item.insert("title", title);
        item.insert("fileName", fileName);
        item.insert("path", videoPath);
        item.insert("videoUrl", QUrl::fromLocalFile(videoPath).toString());
        item.insert("thumbUrl", hasThumb ? QUrl::fromLocalFile(thumbPath).toString() : QString());
        item.insert("sizeText", formatSize(info.size()));
        item.insert("duration", m_titleCache.value("dur:" + fileName).toString());
        item.insert("source", ytId.isEmpty() ? QStringLiteral("local") : QStringLiteral("youtube"));
        item.insert("removable", !info.isSymLink());
        item.insert("isLocal", true);
        next.append(item);
    }

    m_items = next;
    emit itemsChanged();
    runNextThumbJob();
    refreshActiveVideo();
}

void LibraryManager::refreshActiveVideo() {
    if (m_activeProc && m_activeProc->state() != QProcess::NotRunning)
        return;
    if (!m_activeProc) {
        m_activeProc = new QProcess(this);
        connect(m_activeProc, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus) {
            if (exitCode != 0)
                return;
            QString out = QString::fromUtf8(m_activeProc->readAllStandardOutput()).trimmed();
            if (out == QLatin1String("none"))
                out.clear();
            if (out != m_activeVideoPath) {
                m_activeVideoPath = out;
                emit activeVideoChanged();
            }
        });
    }
    m_activeProc->start(m_tools.omarchyShell, {"lock", "video"});
}

void LibraryManager::enqueueThumbJob(const QString &videoPath, const QString &thumbPath) {
    if (m_queuedPaths.contains(videoPath))
        return;
    m_queuedPaths.insert(videoPath);
    m_thumbQueue.enqueue({videoPath, thumbPath});
}

void LibraryManager::runNextThumbJob() {
    if ((m_thumbProc && m_thumbProc->state() != QProcess::NotRunning) || m_thumbQueue.isEmpty())
        return;

    m_currentJob = m_thumbQueue.dequeue();
    m_queuedPaths.remove(m_currentJob.videoPath);
    m_pendingDuration.clear();

    if (!m_probeProc) {
        m_probeProc = new QProcess(this);
        connect(m_probeProc, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus) {
            if (exitCode == 0) {
                const double sec = QString::fromUtf8(m_probeProc->readAllStandardOutput()).trimmed().toDouble();
                m_pendingDuration = formatDuration(sec);
                if (!m_pendingDuration.isEmpty()) {
                    const QString key = QStringLiteral("dur:") + QFileInfo(m_currentJob.videoPath).fileName();
                    m_titleCache.insert(key, m_pendingDuration);
                    saveMetadataCache();
                }
            }
            if (!m_thumbProc) {
                m_thumbProc = new QProcess(this);
                connect(m_thumbProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus) {
                    if (code == 0 && QFileInfo::exists(m_currentJob.thumbPath))
                        updateItemThumbnail(m_currentJob.videoPath, m_currentJob.thumbPath, m_pendingDuration);
                    runNextThumbJob();
                });
            }
            m_thumbProc->start(m_tools.ffmpeg, {
                "-y", "-loglevel", "error", "-ss", "1.0",
                "-i", m_currentJob.videoPath,
                "-frames:v", "1", "-vf", "scale=480:-2", "-q:v", "4",
                m_currentJob.thumbPath
            });
        });
    }

    m_probeProc->start(m_tools.ffprobe, {
        "-v", "error", "-show_entries", "format=duration",
        "-of", "default=nw=1:nk=1", m_currentJob.videoPath
    });
}

void LibraryManager::updateItemThumbnail(const QString &videoPath, const QString &thumbPath, const QString &durationText) {
    bool changed = false;
    const QString thumbUrl = QUrl::fromLocalFile(thumbPath).toString();
    for (int i = 0; i < m_items.size(); ++i) {
        QVariantMap map = m_items[i].toMap();
        if (map.value("path").toString() == videoPath) {
            map.insert("thumbUrl", thumbUrl);
            if (!durationText.isEmpty())
                map.insert("duration", durationText);
            m_items[i] = map;
            changed = true;
            break;
        }
    }
    if (changed)
        emit itemsChanged();
}

bool LibraryManager::deleteVideo(const QString &path, QString *errorOut) {
    QFileInfo info(path);
    if (!info.exists()) {
        if (errorOut) *errorOut = tr("File not found");
        return false;
    }
    if (info.isSymLink()) {
        if (errorOut) *errorOut = tr("Built-in clip cannot be deleted here");
        return false;
    }
    const QString thumbPath = m_thumbsDir + "/" + info.completeBaseName() + ".jpg";
    if (!QFile::remove(path)) {
        if (errorOut) *errorOut = tr("Could not remove %1").arg(info.fileName());
        return false;
    }
    QFile::remove(thumbPath);
    if (m_activeVideoPath == path)
        applyVideo(QString());
    refresh();
    return true;
}

void LibraryManager::applyVideo(const QString &path) {
    if (m_applyProc && m_applyProc->state() != QProcess::NotRunning)
        m_applyProc->kill();

    if (!m_applyProc)
        m_applyProc = new QProcess(this);

    m_applyProc->disconnect(this);
    connect(m_applyProc, &QProcess::finished, this, [this, path](int exitCode, QProcess::ExitStatus) {
        if (exitCode == 0) {
            m_activeVideoPath = path;
            emit activeVideoChanged();
            emit applied(path, true, path.isEmpty() ? tr("Cleared lock wallpaper") : tr("Applied to lock screen"));
        } else {
            emit applied(path, false, tr("Failed to apply lock wallpaper"));
        }
    });

    const QString script = QStringLiteral(
        "path=\"$1\"; pos=\"$2\"; fdir=\"$3\"; shell_cmd=\"$4\"; bg_cmd=\"$5\"; ffmpeg_cmd=\"$6\"; "
        "if [[ -z \"$path\" ]]; then \"$shell_cmd\" lock setVideo \"\"; exit $?; fi; "
        "mkdir -p \"$(dirname \"$pos\")\" \"$fdir\"; "
        "jq -n --arg v \"$path\" '{video:$v,position:0}' > \"$pos.tmp\" 2>/dev/null && mv -f \"$pos.tmp\" \"$pos\" || true; "
        "frame=\"$fdir/frame-$(date +%s%3N).png\"; "
        "if \"$ffmpeg_cmd\" -y -loglevel error -ss 0.5 -i \"$path\" -frames:v 1 \"$frame\" 2>/dev/null && [[ -s \"$frame\" ]]; then "
        "  find \"$fdir\" -maxdepth 1 -name 'frame-*.png' ! -path \"$frame\" -delete 2>/dev/null || true; "
        "  \"$bg_cmd\" \"$frame\" >/dev/null 2>&1 || true; "
        "fi; "
        "\"$shell_cmd\" lock setVideo \"$path\" >/dev/null && "
        "if [[ \"$(\"$shell_cmd\" lock design 2>/dev/null || true)\" != \"my-macos\" ]]; then \"$shell_cmd\" lock setDesign my-macos >/dev/null || true; fi"
    );
    m_applyProc->start("bash", {
        "-c", script, "bash",
        path,
        m_stateDir + "/mac-lock-video-pos.json",
        m_stateDir + "/mac-lock-frames",
        m_tools.omarchyShell,
        m_tools.omarchyBgSet,
        m_tools.ffmpeg
    });
}

void LibraryManager::previewLockScreen() {
    QProcess::startDetached(m_tools.omarchyShell, {"lock", "previewDesign", "my-macos"});
}
