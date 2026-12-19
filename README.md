# Wallreel

A native Omarchy desktop app for browsing, stream-previewing, downloading, and applying macOS-style aerial lock-screen video wallpapers.

## Features
- **Downloaded Library Grid:** Displays cached video wallpapers from `~/.config/omarchy/lock-videos/` with generated thumbnails, durations, file sizes, and the active lock-screen badge.
- **YouTube Search & Link Lookup:** Search YouTube directly via `yt-dlp`, click macOS-inspired aerial presets, or paste any YouTube link.
- **Try Before Downloading:** Stream-preview online wallpapers inside the hero stage with an optional macOS clock overlay before saving to disk.
- **One-Click Apply & Handoff:** Downloads muted fast-start H.264 `.mp4` videos and integrates with `omarchy-shell lock setVideo` and the `my-macos` lock design.
- **Omarchy Native:** Follows your Omarchy theme colors, Hyprland corner rounding, and Omarchy language live.

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `/` | Focus search or paste YouTube URL |
| `Tab` | Switch between Library and Discover |
| `Space` | Play or stop live preview |
| `Enter` | Apply or download selected wallpaper |
| `P` | Preview on macOS lock screen |
| `?` | Show or hide shortcuts |
| `Q` / `Ctrl+Q` | Quit |

## Build & Test

```sh
./bin/test
cmake --install build --prefix ~/.local
```
