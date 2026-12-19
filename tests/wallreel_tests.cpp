#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "test_helpers.h"
#include "theme.h"
#include "translator.h"

using namespace wallreel_test;

class WallreelTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void libraryScansVideosAndProtectsSymlinks() {
        QTemporaryDir dir;
        const QString videos = dir.path() + "/videos";
        const QString thumbs = dir.path() + "/thumbs";
        const QString state = dir.path() + "/state";
        const QString bin = dir.path() + "/bin";
        QVERIFY(QDir().mkpath(videos));
        QVERIFY(QDir().mkpath(bin));

        const QString realVideo = videos + "/yt-abc12345.mp4";
        const QString targetClip = dir.path() + "/builtin.mp4";
        const QString linkClip = videos + "/omarchy-storm.mp4";
        QVERIFY(write(realVideo, "fake-mp4"));
        QVERIFY(write(targetClip, "builtin-mp4"));
        QVERIFY(QFile::link(targetClip, linkClip));

        const QString fakeFfmpeg = bin + "/ffmpeg";
        const QString fakeFfprobe = bin + "/ffprobe";
        const QString fakeShell = bin + "/omarchy-shell";
        const QString fakeBg = bin + "/omarchy-theme-bg-set";
        QVERIFY(write(fakeFfmpeg, "#!/bin/bash\nfor a in \"$@\"; do last=\"$a\"; done\nprintf 'jpg' > \"$last\"\n"));
        QVERIFY(write(fakeFfprobe, "#!/bin/bash\necho '18.5'\n"));
        QVERIFY(write(fakeShell, "#!/bin/bash\nif [[ \"$1 $2\" == 'lock video' ]]; then echo \"" + realVideo.toUtf8() + "\"; fi\n"));
        QVERIFY(write(fakeBg, "#!/bin/bash\nexit 0\n"));
        for (const QString &p : {fakeFfmpeg, fakeFfprobe, fakeShell, fakeBg})
            QFile::setPermissions(p, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);

        WallTools tools{fakeFfmpeg, fakeFfprobe, "yt-dlp", fakeShell, fakeBg};
        LibraryManager lib(videos, thumbs, state, tools);
        lib.rememberTitle("abc12345", "Alpine Ridge");
        lib.refresh();

        QCOMPARE(lib.items().size(), 2);
        QTRY_COMPARE(lib.activeVideoPath(), realVideo);
        QVERIFY(lib.containsVideoId("abc12345"));
        QCOMPARE(lib.titleForId("abc12345"), QString("Alpine Ridge"));

        QString err;
        QVERIFY(!lib.deleteVideo(linkClip, &err));
        QVERIFY(!err.isEmpty());
        QVERIFY(lib.deleteVideo(realVideo, &err));
        QCOMPARE(lib.items().size(), 1);
    }

    void youtubeParsesJsonAndUrls() {
        QVERIFY(YouTubeClient::looksLikeYouTubeUrl("https://www.youtube.com/watch?v=dQw4w9WgXcQ"));
        QVERIFY(YouTubeClient::looksLikeYouTubeUrl("https://youtu.be/abc12345"));
        QVERIFY(!YouTubeClient::looksLikeYouTubeUrl("4k aerial snow mountains"));

        const QByteArray sample =
            "{\"id\":\"abc12345\",\"title\":\"Ocean Waves\",\"uploader\":\"Nature 4K\",\"duration\":75}\n"
            "invalid-json\n"
            "{\"id\":\"xyz98765\",\"title\":\"Snow Peaks\",\"channel\":\"Aerials\",\"duration_string\":\"02:10\",\"thumbnail\":\"https://example.com/t.jpg\"}\n";
        const QVariantList parsed = YouTubeClient::parseSearchJsonLines(sample);
        QCOMPARE(parsed.size(), 2);
        QCOMPARE(parsed[0].toMap().value("duration").toString(), QString("1:15"));
        QCOMPARE(parsed[1].toMap().value("thumbUrl").toString(), QString("https://example.com/t.jpg"));
    }

    void backendSearchTryAndDownloadWithMocks() {
        QTemporaryDir dir;
        const QString videos = dir.path() + "/videos";
        const QString thumbs = dir.path() + "/thumbs";
        const QString state = dir.path() + "/state";
        const QString bin = dir.path() + "/bin";
        QVERIFY(QDir().mkpath(bin));

        const QString fakeYt = bin + "/yt-dlp";
        const QString fakeFfmpeg = bin + "/ffmpeg";
        const QString fakeFfprobe = bin + "/ffprobe";
        const QString fakeShell = bin + "/omarchy-shell";
        const QString fakeBg = bin + "/omarchy-theme-bg-set";

        QVERIFY(write(fakeYt,
            "#!/bin/bash\n"
            "if [[ \" $* \" == *\" --dump-json \"* ]]; then\n"
            "  echo '{\"id\":\"vid99999\",\"title\":\"Glacier Flight\",\"channel\":\"Sky 4K\",\"duration\":42}'\n"
            "elif [[ \" $* \" == *\" -g \"* ]]; then\n"
            "  echo 'https://stream.example.invalid/video.mp4'\n"
            "else\n"
            "  out=\"\"\n"
            "  for ((i=1;i<=$#;i++)); do if [[ \"${!i}\" == \"-o\" ]]; then j=$((i+1)); out=\"${!j}\"; fi; done\n"
            "  echo '[download]  50.0% of 10.00MiB'\n"
            "  printf 'raw' > \"${out/%(ext)s/mp4}\"\n"
            "fi\n"));
        QVERIFY(write(fakeFfprobe, "#!/bin/bash\necho 'h264'\n"));
        QVERIFY(write(fakeFfmpeg, "#!/bin/bash\nfor a in \"$@\"; do last=\"$a\"; done\nprintf 'mp4data' > \"$last\"\n"));
        QVERIFY(write(fakeShell, "#!/bin/bash\nif [[ \"$1 $2\" == 'lock design' ]]; then echo 'my-macos'; fi\n"));
        QVERIFY(write(fakeBg, "#!/bin/bash\nexit 0\n"));
        for (const QString &p : {fakeYt, fakeFfmpeg, fakeFfprobe, fakeShell, fakeBg})
            QFile::setPermissions(p, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);

        WallTools tools{fakeFfmpeg, fakeFfprobe, fakeYt, fakeShell, fakeBg};
        Backend backend(videos, thumbs, state, tools);
        backend.search("glacier");
        QTRY_COMPARE(backend.searchResults().size(), 1);
        QCOMPARE(backend.tabIndex(), 1);
        QCOMPARE(backend.selectedItem().value("title").toString(), QString("Glacier Flight"));

        backend.trySelected();
        QTRY_COMPARE(backend.previewVideoUrl(), QString("https://stream.example.invalid/video.mp4"));

        backend.downloadSelected(true);
        QTRY_COMPARE(backend.localCount(), 1);
        QTRY_COMPARE(backend.activeVideoPath(), videos + "/yt-vid99999.mp4");
        QCOMPARE(backend.searchResults().first().toMap().value("downloaded").toBool(), true);
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        WallTools noop{"true", "true", "true", "true", "true"};
        Backend backend(dir.path() + "/videos", dir.path() + "/thumbs", dir.path() + "/state", noop);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *libTab = item(window->contentItem(), "libraryTab");
        QVERIFY(libTab);
        QCOMPARE(backend.tabIndex(), 0);
        QTest::keyClick(window, Qt::Key_Tab);
        QCOMPARE(backend.tabIndex(), 1);
        QTest::keyClick(window, Qt::Key_Tab);
        QCOMPARE(backend.tabIndex(), 0);

        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(WallreelTests)
#include "wallreel_tests.moc"
