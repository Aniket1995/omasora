# OmaSora — Omarchy Plugin Planning & Architecture

## Goal
Keep **OmaSora** simple: a lightweight **Omarchy Shell plugin** (`bar-widget` + `KeyboardPanel`) and terminal CLI (`bin/omasora`) for pasting a YouTube URL (or picking a cached clip) to set an Omarchy lock-screen video wallpaper, with an optional bundled `Oma-Sora` lock design (`designs/OmaSora.qml`, ID `my-omasora`).

## Core Features
1. **Paste YouTube URL & Apply:** Paste any YouTube link into the bar panel (or run `omasora set <url>` in a terminal) to download, optimize to muted fast-start H.264 `.mp4`, and apply via `omarchy-shell lock setVideo`.
2. **Saved Wallpapers List:** Lists cached videos in `~/.config/omarchy/lock-videos/` with one-click apply, two-step delete (protecting symlinks), and **Static Wallpaper** clear.
3. **Optional Oma-Sora Lock Design:** Bundles `designs/OmaSora.qml` with a one-click **Install Oma-Sora Lock** action (`omasora install-design`).
4. **Omarchy Native:** Validated by `omarchy plugin validate`, zero idle timers or background processes, live theme colors (`qs.Commons`), `KeyboardPanel` focus/motion, RTL mirroring, and `Commons.Translations` (`i18n/en.json`, `i18n/da.json`).

## File Layout
- `manifest.json` — Omarchy plugin manifest (`id: io.github.aniket1995.omasora`, `bar-widget`).
- `BarWidget.qml` — Bar icon + lazy `KeyboardPanel` for pasting a YouTube URL and managing saved wallpapers.
- `bin/omasora` — Standalone terminal CLI + backend helper (`set`, `apply`, `list`, `status`, `clear`, `delete`, `preview`, `install-design`).
- `designs/OmaSora.qml` — Optional `Oma-Sora` (`my-omasora`) video lock-screen design.
- `i18n/en.json`, `i18n/da.json` — Flat translation catalogs.
- `tests/test_plugin.sh` — Manifest, i18n, security, and CLI integration tests with mocked tools.
