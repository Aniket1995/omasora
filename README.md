# OmaSora — Live Lockscreen

![Live Lockscreen panel preview](preview.png)

**[Watch 50s demo video](screenshots/demo.mp4)** — copy a YouTube URL, apply in OmaSora, see the matching static desktop frame, lock, and unlock.

Video wallpapers for your **lock screen** with a matching **static still frame on your desktop** — just like macOS, with zero background video CPU on your desktop.

### How it works
- **Lock screen:** Smooth looping video (via Lock Screen Explorer / optional `OmaSora` design).
- **Desktop:** Matching full-resolution still frame extracted automatically from the video.

## Features
- **Bar Widget + Quick Panel:** Click the bar icon (`󰈰`), paste a YouTube URL, and press `Enter` to download (up to 4K `2160p` lossless stream-copy), extract a full-resolution desktop still frame, and apply it.
- **Thumbnail Previews & Descriptive Names:** Shows a true aspect-ratio preview card and row thumbnails, automatically resolves YouTube video titles into readable filenames (`<title>--yt-<id>.mp4`), and lets you rename or delete clips with two-step confirmation (built-in symlinks are protected).
- **Terminal CLI:** Run `bin/omasora` directly from any shell without opening UI.
- **Optional Frosted-Glass Lock Design:** Includes `designs/OmaSora.qml` (registered as `my-omasora` by Lock Screen Explorer), installed only on explicit user action (**Install Lock Design** button or `bin/omasora install-design`).

## macOS Live Wallpaper Gallery

Sample stills from macOS Tahoe & Sonoma live wallpapers tested with OmaSora:

| Himalayas Peak (Tahoe) | Tahoe Day (Tahoe) | Tea Gardens (Tahoe) |
|---|---|---|
| ![Himalayas Peak](screenshots/macos-tahoe-himalayas.jpg) | ![Tahoe Day](screenshots/macos-tahoe-lake.jpg) | ![Tea Gardens](screenshots/macos-tahoe-tea.jpg) |

| Goa Beaches (Tahoe) | Dolphins 4K (Sonoma) | Palau Jellies (Sonoma) |
|---|---|---|
| ![Goa Beaches](screenshots/macos-tahoe-goa-beaches.jpg) | ![Dolphins 4K](screenshots/macos-sonoma-dolphins.jpg) | ![Palau Jellies](screenshots/macos-sonoma-palau-jellies.jpg) |

*(Screenshots are shown for preview only; videos are downloaded locally by the user via YouTube URL or local file.)*

## Install

```sh
omarchy plugin add https://github.com/Aniket1995/omasora.git --enable
```

## Remove

```sh
omarchy plugin remove io.github.aniket1995.omasora
```

## Dependencies
- [`io.github.sirjul1337.lock-explorer`](https://github.com/SirJul1337/lock-explorer) (provides `omarchy-shell lock setVideo` / `previewDesign`)
- `yt-dlp`, `ffmpeg`, `ffprobe`, `jq`, `curl`

## Terminal CLI Usage

```sh
~/.config/omarchy/plugins/io.github.aniket1995.omasora/bin/omasora set "https://www.youtube.com/watch?v=..."
~/.config/omarchy/plugins/io.github.aniket1995.omasora/bin/omasora list
~/.config/omarchy/plugins/io.github.aniket1995.omasora/bin/omasora rename <file|id> "Swiss Alps 4K"
~/.config/omarchy/plugins/io.github.aniket1995.omasora/bin/omasora clear
~/.config/omarchy/plugins/io.github.aniket1995.omasora/bin/omasora install-design
```

## Validate & Test

```sh
omarchy plugin validate .
./tests/test_plugin.sh
omarchy agent look plugin .
```
