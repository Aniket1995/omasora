#include "youtubeclient.h"

#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QTemporaryDir>

namespace {

QString pickThumbnail(const QJsonObject &obj, const QString &id) {
    const QString direct = obj.value("thumbnail").toString();
    if (!direct.isEmpty())
        return direct;
    const QJsonArray thumbs = obj.value("thumbnails").toArray();
    QString best;
    int bestWidth = -1;
    for (const QJsonValue &val : thumbs) {
        const QJsonObject t = val.toObject();
        const int w = t.value("width").toInt();
        const QString url = t.value("url").toString();
        if (!url.isEmpty() && w >= bestWidth) {
            bestWidth = w;
            best = url;
        }
    }
    if (!best.isEmpty())
        return best;
    return id.isEmpty() ? QString() : QStringLiteral("https://i.ytimg.com/vi/%1/hqdefault.jpg").arg(id);
}

QString sanitizeId(const QString &raw) {
    QString clean;
    clean.reserve(raw.size());
    for (const QChar c : raw) {
        if (c.isLetterOrNumber() || c == '-' || c == '_')
            clean += c;
    }
    return clean;
}

} // namespace

YouTubeClient::YouTubeClient(QString videosDir, WallTools tools, QObject *parent)
    : QObject(parent)
    , m_videosDir(std::move(videosDir))
    , m_tools(std::move(tools)) {}

YouTubeClient::~YouTubeClient() {
    cancelAll();
}

bool YouTubeClient::looksLikeYouTubeUrl(const QString &input) {
    static const QRegularExpression rx(QStringLiteral("^https?://(www\\.|m\\.|music\\.)?(youtube\\.com|youtu\\.be)/"));
    return rx.match(input.trimmed()).hasMatch();
}

QVariantList YouTubeClient::parseSearchJsonLines(const QByteArray &raw) {
    QVariantList list;
    const QList<QByteArray> lines = raw.split('\n');
    for (const QByteArray &line : lines) {
        const QByteArray trimmed = line.trimmed();
        if (trimmed.isEmpty())
            continue;
        const QJsonDocument doc = QJsonDocument::fromJson(trimmed);
        if (!doc.isObject())
            continue;
        const QJsonObject obj = doc.object();
        const QString id = sanitizeId(obj.value("id").toString());
        if (id.isEmpty())
            continue;

        QString duration = obj.value("duration_string").toString();
        if (duration.isEmpty() && obj.value("duration").toDouble() > 0.0)
            duration = LibraryManager::formatDuration(obj.value("duration").toDouble());

        QString url = obj.value("webpage_url").toString();
        if (url.isEmpty())
            url = obj.value("url").toString();
        if (url.isEmpty() || !url.startsWith("http"))
            url = QStringLiteral("https://www.youtube.com/watch?v=%1").arg(id);

        const QString channel = !obj.value("channel").toString().isEmpty()
            ? obj.value("channel").toString()
            : obj.value("uploader").toString();

        QVariantMap item;
        item.insert("id", id);
        item.insert("videoId", id);
        item.insert("title", obj.value("title").toString(id));
        item.insert("channel", channel);
        item.insert("duration", duration);
        item.insert("pageUrl", url);
        item.insert("thumbUrl", pickThumbnail(obj, id));
        item.insert("isLocal", false);
        item.insert("removable", false);
        item.insert("source", QStringLiteral("youtube"));
        list.append(item);
    }
    return list;
}

void YouTubeClient::search(const QString &queryOrUrl) {
    const QString trimmed = queryOrUrl.trimmed();
    if (trimmed.isEmpty()) {
        emit searchFinished({}, false, tr("Enter a search query or YouTube URL"));
        return;
    }

    if (m_searchProc && m_searchProc->state() != QProcess::NotRunning) {
        m_cancelling = true;
        m_searchProc->kill();
        m_searchProc->waitForFinished(500);
        m_cancelling = false;
    }
    if (!m_searchProc)
        m_searchProc = new QProcess(this);

    m_searchProc->disconnect(this);
    connect(m_searchProc, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus) {
        if (m_cancelling)
            return;
        const QByteArray stdoutData = m_searchProc->readAllStandardOutput();
        const QVariantList results = parseSearchJsonLines(stdoutData);
        if (exitCode != 0 && results.isEmpty()) {
            const QString err = QString::fromUtf8(m_searchProc->readAllStandardError()).trimmed();
            emit searchFinished({}, false, err.isEmpty() ? tr("Search failed") : err.section('\n', -1));
            return;
        }
        emit searchFinished(results, true, {});
    });

    const QString target = looksLikeYouTubeUrl(trimmed)
        ? trimmed
        : QStringLiteral("ytsearch12:%1").arg(trimmed);
    QStringList args{"--no-playlist", "--dump-json", "--skip-download"};
    if (!looksLikeYouTubeUrl(trimmed))
        args << "--flat-playlist";
    args << target;
    m_searchProc->start(m_tools.ytdlp, args);
}

void YouTubeClient::resolveStreamUrl(const QString &url) {
    if (url.trimmed().isEmpty()) {
        emit streamResolved(url, {}, false, tr("Missing video URL"));
        return;
    }
    if (m_streamProc && m_streamProc->state() != QProcess::NotRunning) {
        m_cancelling = true;
        m_streamProc->kill();
        m_streamProc->waitForFinished(500);
        m_cancelling = false;
    }
    if (!m_streamProc)
        m_streamProc = new QProcess(this);

    m_streamProc->disconnect(this);
    connect(m_streamProc, &QProcess::finished, this, [this, url](int exitCode, QProcess::ExitStatus) {
        if (m_cancelling)
            return;
        const QString out = QString::fromUtf8(m_streamProc->readAllStandardOutput()).trimmed();
        const QString firstLine = out.section('\n', 0, 0).trimmed();
        if (exitCode != 0 || firstLine.isEmpty()) {
            const QString err = QString::fromUtf8(m_streamProc->readAllStandardError()).trimmed();
            emit streamResolved(url, {}, false, err.isEmpty() ? tr("Could not start stream preview") : err.section('\n', -1));
            return;
        }
        emit streamResolved(url, firstLine, true, {});
    });

    m_streamProc->start(m_tools.ytdlp, {
        "--no-playlist", "-g",
        "-f", "b[ext=mp4][height<=1080]/bv*[vcodec^=avc1][height<=1080]/bv*[height<=1080]/b",
        url
    });
}

void YouTubeClient::download(const QString &url, const QString &videoId, const QString &title) {
    if (isDownloading()) {
        emit downloadFinished(videoId, title, {}, false, tr("Another download is already running"));
        return;
    }
    const QString cleanId = sanitizeId(videoId);
    if (url.trimmed().isEmpty() || cleanId.isEmpty()) {
        emit downloadFinished(videoId, title, {}, false, tr("Invalid video reference"));
        return;
    }

    QDir().mkpath(m_videosDir);
    const QString outFile = m_videosDir + "/yt-" + cleanId + ".mp4";
    if (QFileInfo::exists(outFile) && QFileInfo(outFile).size() > 0) {
        emit downloadProgress(1.0, tr("Already cached"));
        emit downloadFinished(cleanId, title, outFile, true, {});
        return;
    }

    auto *tmpDir = new QTemporaryDir();
    if (!tmpDir->isValid()) {
        delete tmpDir;
        emit downloadFinished(cleanId, title, {}, false, tr("Could not create temporary directory"));
        return;
    }

    m_locker = std::make_unique<QEventLoopLocker>();
    if (!m_downloadProc)
        m_downloadProc = new QProcess(this);
    m_downloadProc->disconnect(this);
    m_downloadProc->setProcessChannelMode(QProcess::MergedChannels);

    const QString tmpPath = tmpDir->path();
    connect(m_downloadProc, &QProcess::readyReadStandardOutput, this, [this]() {
        static const QRegularExpression pctRx(QStringLiteral("\\[download\\]\\s+([0-9]+(?:\\.[0-9]+)?)%"));
        const QString chunk = QString::fromUtf8(m_downloadProc->readAllStandardOutput());
        auto it = pctRx.globalMatch(chunk);
        double latest = -1.0;
        while (it.hasNext())
            latest = it.next().captured(1).toDouble() / 100.0;
        if (latest >= 0.0)
            emit downloadProgress(qBound(0.0, latest * 0.85, 0.85), tr("Downloading…"));
    });

    connect(m_downloadProc, &QProcess::finished, this, [this, tmpDir, tmpPath, outFile, cleanId, title](int exitCode, QProcess::ExitStatus) {
        if (m_cancelling) {
            delete tmpDir;
            releaseDownloadLocker();
            emit downloadFinished(cleanId, title, {}, false, tr("Cancelled"));
            return;
        }
        if (exitCode != 0) {
            delete tmpDir;
            releaseDownloadLocker();
            emit downloadFinished(cleanId, title, {}, false, tr("Download failed"));
            return;
        }
        const QStringList files = QDir(tmpPath).entryList({"raw.*"}, QDir::Files);
        if (files.isEmpty()) {
            delete tmpDir;
            releaseDownloadLocker();
            emit downloadFinished(cleanId, title, {}, false, tr("Downloaded file missing"));
            return;
        }
        const QString rawFile = tmpPath + "/" + files.first();
        emit downloadProgress(0.88, tr("Optimizing MP4…"));
        startEncodeStep(tmpPath, rawFile, outFile, cleanId, title);
        // tmpDir is deleted once the encode process finishes.
        m_downloadProc->setProperty("_tmpDirPtr", QVariant::fromValue(reinterpret_cast<quintptr>(tmpDir)));
    });

    emit downloadProgress(0.02, tr("Starting download…"));
    m_downloadProc->start(m_tools.ytdlp, {
        "--no-playlist", "--newline",
        "-f", "bv*[vcodec^=avc1][height<=1440]/bv*[height<=1440]/b[height<=1440]/b",
        "-o", tmpPath + "/raw.%(ext)s",
        url
    });
}

void YouTubeClient::startEncodeStep(const QString &tmpDir, const QString &rawFile, const QString &outFile,
                                    const QString &videoId, const QString &title) {
    m_downloadProc->disconnect(this);
    m_downloadProc->setProcessChannelMode(QProcess::SeparateChannels);

    connect(m_downloadProc, &QProcess::finished, this, [this, outFile, videoId, title](int exitCode, QProcess::ExitStatus) {
        const quintptr ptr = m_downloadProc->property("_tmpDirPtr").value<quintptr>();
        m_downloadProc->setProperty("_tmpDirPtr", 0);
        delete reinterpret_cast<QTemporaryDir *>(ptr);
        releaseDownloadLocker();

        if (m_cancelling) {
            emit downloadFinished(videoId, title, {}, false, tr("Cancelled"));
            return;
        }
        if (exitCode != 0 || !QFileInfo::exists(outFile)) {
            emit downloadFinished(videoId, title, {}, false, tr("Video conversion failed"));
            return;
        }
        emit downloadProgress(1.0, tr("Saved"));
        emit downloadFinished(videoId, title, outFile, true, {});
    });

    const QString script = QStringLiteral(
        "raw=\"$1\"; tmp_out=\"$2/out.mp4\"; final=\"$3\"; ffprobe_cmd=\"$4\"; ffmpeg_cmd=\"$5\"; "
        "codec=$(\"$ffprobe_cmd\" -v error -select_streams v:0 -show_entries stream=codec_name -of default=nw=1:nk=1 \"$raw\" 2>/dev/null | head -n 1 || true); "
        "if [[ \"$codec\" == \"h264\" ]]; then "
        "  \"$ffmpeg_cmd\" -y -loglevel error -i \"$raw\" -c:v copy -an -movflags +faststart \"$tmp_out\"; "
        "else "
        "  \"$ffmpeg_cmd\" -y -loglevel error -i \"$raw\" -c:v libx264 -preset fast -crf 20 -pix_fmt yuv420p -an -movflags +faststart \"$tmp_out\"; "
        "fi && mv -f \"$tmp_out\" \"$final\""
    );
    m_downloadProc->start("bash", {"-c", script, "bash", rawFile, tmpDir, outFile, m_tools.ffprobe, m_tools.ffmpeg});
}

void YouTubeClient::cancelAll() {
    m_cancelling = true;
    for (QProcess *proc : {m_searchProc, m_streamProc, m_downloadProc}) {
        if (proc && proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(500);
        }
    }
    if (m_downloadProc) {
        const quintptr ptr = m_downloadProc->property("_tmpDirPtr").value<quintptr>();
        if (ptr) {
            m_downloadProc->setProperty("_tmpDirPtr", 0);
            delete reinterpret_cast<QTemporaryDir *>(ptr);
        }
    }
    releaseDownloadLocker();
    m_cancelling = false;
}

void YouTubeClient::releaseDownloadLocker() {
    m_locker.reset();
}
