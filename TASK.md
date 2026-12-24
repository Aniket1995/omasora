# Wallreel — Task Breakdown

Date: 2026-12-21

## Convert to Simple Omarchy Shell Plugin
- [x] Remove C++/CMake desktop app scaffolding (`src/`, `CMakeLists.txt`, `share/`, `tests/*.cpp`)
- [x] Create `manifest.json` (`io.github.aniket1995.wallreel`) and bundle `designs/OmaGlass.qml`
- [x] Implement `bin/wallreel` CLI (`set`, `apply`, `list`, `status --json`, `clear`, `delete`, `preview`, `install-design`) with strict input/path safety
- [x] Build `BarWidget.qml` using `BarIconButton`, `KeyboardPanel`, `TextField`, `Button`, `Translations`, and plain-text safety
- [x] Create `i18n/en.json` and `i18n/da.json` catalogs
- [x] Add `tests/test_plugin.sh`, update `.github/workflows/test.yml` and `README.md`
- [x] Run `omarchy plugin validate`, `tests/test_plugin.sh`, and `omarchy agent look plugin`
- [x] Rename display title to `Live Wallpapers`, auto-resolve/rename YouTube videos from oEmbed/metadata, and add panel + row thumbnail previews
