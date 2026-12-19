# Wallreel — Task Breakdown

Date: 2026-12-19

## Milestones
- [x] Scaffold Omarchy C++/Qt Quick project (`wallreel`) and verify starter `bin/test`
- [x] Create `LibraryManager` (`src/librarymanager.{h,cpp}`) for scanning videos & generating thumbnails
- [x] Create `YouTubeClient` (`src/youtubeclient.{h,cpp}`) for search, stream preview, and H.264 MP4 caching
- [x] Implement `Backend` (`src/backend.{h,cpp}`) wiring library, search, try-stream, download, apply, delete
- [x] Build modular macOS-style QML UI (`Main.qml`, `PreviewStage.qml`, `WallTile.qml`, `HelpPopup.qml`, `VideoPreview.qml`)
- [x] Update `en.json` / `da.json` translation catalogs and `tests/wallreel_tests.cpp`
- [x] Run `qmllint`, `bin/test`, `omarchy agent look app` (dark/light/da), and install to `~/.local`
- [x] Update `README.md` with usage and shortcuts

## Discovered During Work
- Refreshed `Backend::m_selectedItem` when async thumbnail/duration jobs finish so `PreviewStage` updates immediately on launch.
- Switched secondary metadata labels from `theme.colors.muted` to `theme.foreground` at 0.65–0.75 opacity for consistent contrast across dark and light themes.
