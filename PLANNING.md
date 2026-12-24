# Wallreel — Omarchy Plugin Planning & Architecture

## Goal
Keep **Wallreel** simple: a lightweight **Omarchy Shell plugin** (`bar-widget` + `KeyboardPanel`) and terminal CLI (`bin/wallreel`) for pasting a YouTube URL (or picking a cached clip) to set an Omarchy lock-screen video wallpaper, with an optional bundled `Oma-Glass` lock design (`designs/OmaGlass.qml`, ID `my-omaglass`).

## Core Features
1. **Paste YouTube URL & Apply:** Paste any YouTube link into the bar panel (or run `wallreel set <url>` in a terminal) to download, optimize to muted fast-start H.264 `.mp4`, and apply via `omarchy-shell lock setVideo`.
2. **Saved Wallpapers List:** Lists cached videos in `~/.config/omarchy/lock-videos/` with one-click apply, two-step delete (protecting symlinks), and **Static Wallpaper** clear.
3. **Optional Oma-Glass Lock Design:** Bundles `designs/OmaGlass.qml` with a one-click **Install Oma-Glass Lock** action (`wallreel install-design`).
4. **Omarchy Native:** Validated by `omarchy plugin validate`, zero idle timers or background processes, live theme colors (`qs.Commons`), `KeyboardPanel` focus/motion, RTL mirroring, and `Commons.Translations` (`i18n/en.json`, `i18n/da.json`).

## File Layout
- `manifest.json` — Omarchy plugin manifest (`id: io.github.aniket1995.wallreel`, `bar-widget`).
- `BarWidget.qml` — Bar icon + lazy `KeyboardPanel` for pasting a YouTube URL and managing saved wallpapers.
- `bin/wallreel` — Standalone terminal CLI + backend helper (`set`, `apply`, `list`, `status`, `clear`, `delete`, `preview`, `install-design`).
- `designs/OmaGlass.qml` — Optional `Oma-Glass` (`my-omaglass`) video lock-screen design.
- `i18n/en.json`, `i18n/da.json` — Flat translation catalogs.
- `tests/test_plugin.sh` — Manifest, i18n, security, and CLI integration tests with mocked tools.
