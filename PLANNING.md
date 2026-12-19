# Wallreel — Planning & Architecture

## Goal
Build **Wallreel**, a native Omarchy desktop app (C++17 + Qt Quick / Material) inspired by macOS's Aerial Wallpaper Manager for managing, previewing, searching, trying, and downloading lock-screen & desktop video wallpapers.

## Core Features
1. **Downloaded Library Grid:** Lists all cached video wallpapers in `~/.config/omarchy/lock-videos/` with cached `ffmpeg` thumbnails, duration/size metadata, active lock-screen indicator, one-click **Apply**, **Lock Preview**, and **Delete**.
2. **Search & URL Lookup:** Search YouTube directly via `yt-dlp` (`ytsearch12:`) or paste a YouTube URL, plus curated macOS-style aerial category chips.
3. **Try Before Downloading:** Resolve a direct stream URL (`yt-dlp -g`) and preview it live in the hero stage (with an optional macOS clock overlay) before committing disk space.
4. **Download & Apply:** Cache liked videos locally as muted fast-start H.264 `.mp4` files in `~/.config/omarchy/lock-videos/`, reset position state, seed the initial frame, and apply to `omarchy-shell lock setVideo`.
5. **Omarchy Integration:** Live Omarchy theme palette (`Theme`), Hyprland corner rounding, Omarchy translations (`Translator`), keyboard shortcuts, and `.desktop` launcher installation.

## Architecture & File Layout
- `src/backend.{h,cpp}` — Facade `QObject` coordinating library, search, stream-preview, and download state for QML.
- `src/librarymanager.{h,cpp}` — Scans `~/.config/omarchy/lock-videos/`, extracts metadata (`ffprobe`) and cached thumbnails (`ffmpeg`), tracks active video.
- `src/youtubeclient.{h,cpp}` — Runs async `yt-dlp` & `ffmpeg` jobs (search, stream URL resolution, download/remux) with cancellation and testable command injection.
- `src/theme.{h,cpp}`, `src/translator.{h,cpp}` — Omarchy theme & language watchers.
- `src/Main.qml`, `src/PreviewStage.qml`, `src/WallTile.qml`, `src/HelpPopup.qml` — Modular Qt Quick UI (<300 lines each).
- `src/i18n/en.json`, `src/i18n/da.json` — Complete translation catalogs.
- `tests/wallreel_tests.cpp` — Unit tests for library scanning, YouTube JSON parsing, stream/download workflows with mocked scripts, theme/translator/i18n checks, and offscreen QML UI tests.
