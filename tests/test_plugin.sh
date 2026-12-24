#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local got="$1" expected="$2" msg="$3"
  [[ "$got" == "$expected" ]] || fail "$msg (expected '$expected', got '$got')"
}

assert_contains() {
  local haystack="$1" needle="$2" msg="$3"
  [[ "$haystack" == *"$needle"* ]] || fail "$msg (expected '$needle' in '$haystack')"
}

echo "[1/6] Checking manifest.json and no symlinks..."
jq -e '.schemaVersion == 1 and .id == "io.github.aniket1995.wallreel" and .name == "Live Lockscreen" and (.kinds | index("bar-widget") != null) and .entryPoints.barWidget == "BarWidget.qml"' "$ROOT/manifest.json" >/dev/null
[[ -f "$ROOT/BarWidget.qml" && -x "$ROOT/bin/wallreel" && -f "$ROOT/bin/wallreel-lib.sh" && -f "$ROOT/designs/OmaSora.qml" ]] || fail "missing required plugin files"
link=$(find "$ROOT" -name .git -prune -o -type l -print -quit)
[[ -z "$link" ]] || fail "symlink found inside plugin: $link"

if command -v omarchy-plugin-validate >/dev/null 2>&1; then
  omarchy-plugin-validate "$ROOT"
fi

echo "[2/6] Checking i18n catalogs parity and BarWidget.qml PlainText safety..."
en_keys=$(jq -r 'keys[]' "$ROOT/i18n/en.json" | sort)
da_keys=$(jq -r 'keys[]' "$ROOT/i18n/da.json" | sort)
assert_eq "$da_keys" "$en_keys" "da.json keys must match en.json"
grep -q "textFormat: Text.PlainText" "$ROOT/BarWidget.qml" || fail "BarWidget.qml must use Text.PlainText"
grep -q "safeText" "$ROOT/BarWidget.qml" || fail "BarWidget.qml must sanitize dynamic tooltip text"

echo "[3/6] Setting up isolated mock environment..."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/home/.config/omarchy/lock-videos" "$TMP/home/.config/omarchy/lock-designs" "$TMP/bin" "$TMP/state"

cat > "$TMP/bin/yt-dlp" <<'EOF'
#!/bin/bash
if [[ " $* " == *" --print "* ]]; then
  if [[ " $* " == *"longvid99"* ]]; then
    echo "longvid99"
    echo "Long 4K Anime Compilation"
    echo "2495"
    echo "5765470736"
    exit 0
  fi
  echo "vid12345"
  echo "<img src=\"x\">Alpine Aerial"
  echo "120"
  echo "10000000"
  exit 0
fi
if [[ " $* " != *"height<=2160"* ]]; then
  echo "missing 4K height<=2160 selector" >&2
  exit 1
fi
if [[ " $* " == *"longvid99"* ]]; then
  [[ " $* " == *"--download-sections *0-90"* ]] || { echo "missing --download-sections for long video" >&2; exit 1; }
else
  [[ " $* " == *"--max-filesize"* ]] || { echo "missing --max-filesize bound" >&2; exit 1; }
fi
out=""
for ((i=1; i<=$#; i++)); do
  if [[ "${!i}" == "-o" ]]; then j=$((i+1)); out="${!j}"; fi
done
echo "[download]  50.0% of 10.00MiB"
echo "[download]  10.0% of 1.00MiB"
echo "[download]  75.0% of 10.00MiB"
printf 'rawdata' > "${out/%(ext)s/mp4}"
EOF

cat > "$TMP/bin/ffprobe" <<'EOF'
#!/bin/bash
if [[ " $* " == *"stream=codec_name"* ]]; then
  echo "vp9"
fi
EOF

cat > "$TMP/bin/ffmpeg" <<'EOF'
#!/bin/bash
if [[ " $* " == *"-movflags +faststart"* && " $* " != *"-c:v copy"* ]]; then
  echo "should stream-copy vp9 without lossy re-encode" >&2
  exit 1
fi
if [[ " $* " == *"-movflags +faststart"* ]]; then
  [[ " $* " == *" -t "* && " $* " == *" -fs "* ]] || { echo "missing ffmpeg -t/-fs bounds" >&2; exit 1; }
fi
for a in "$@"; do last="$a"; done
# Write >4 KiB so apply_frame_file size sanity guard passes.
head -c 6144 /dev/zero > "$last"
EOF

cat > "$TMP/bin/omarchy-theme-bg-set" <<'EOF'
#!/bin/bash
echo "$1" > "${WALLREEL_TEST_BG_LOG:-/dev/null}"
EOF

cat > "$TMP/bin/omarchy-shell" <<'EOF'
#!/bin/bash
state_file="${WALLREEL_TEST_SHELL_STATE}"
if [[ "$1 $2" == "lock video" ]]; then
  cat "$state_file" 2>/dev/null || echo "none"
elif [[ "$1 $2" == "lock setVideo" ]]; then
  printf '%s' "${3:-}" > "$state_file"
elif [[ "$1 $2" == "lock design" ]]; then
  cat "$state_file.design" 2>/dev/null || echo "classic"
elif [[ "$1 $2" == "lock setDesign" ]]; then
  printf '%s' "${3:-}" > "$state_file.design"
elif [[ "$1 $2" == "lock previewDesign" ]]; then
  echo "previewing:${3:-}"
elif [[ "$1 $2" == "background setInstant" ]]; then
  printf '%s' "${3:-}" > "${WALLREEL_TEST_BG_LOG:-/dev/null}"
fi
EOF
chmod +x "$TMP/bin/"*

export HOME="$TMP/home"
export WALLREEL_VIDEOS_DIR="$TMP/home/.config/omarchy/lock-videos"
export WALLREEL_DESIGNS_DIR="$TMP/home/.config/omarchy/lock-designs"
export WALLREEL_PLUGINS_DIR="$TMP/home/.config/omarchy/plugins"
export WALLREEL_CACHE_DIR="$TMP/cache"
export WALLREEL_STATE_DIR="$TMP/state"
export WALLREEL_YTDLP="$TMP/bin/yt-dlp"
export WALLREEL_FFMPEG="$TMP/bin/ffmpeg"
export WALLREEL_FFPROBE="$TMP/bin/ffprobe"
export WALLREEL_SHELL="$TMP/bin/omarchy-shell"
export WALLREEL_BG_SET="$TMP/bin/omarchy-theme-bg-set"
export WALLREEL_TEST_SHELL_STATE="$TMP/shell-video"
export WALLREEL_TEST_BG_LOG="$TMP/bg-set.log"
export WALLREEL_OFFLINE="1"

echo "[4/6] Testing CLI set, status --json, rename, thumbUrl, clear, delete, install-design..."
out=$("$ROOT/bin/wallreel" set "https://youtu.be/vid12345")
expected_file="$WALLREEL_VIDEOS_DIR/img-src-x-alpine-aerial--yt-vid12345.mp4"
assert_contains "$out" "Applied: $expected_file" "set should save descriptive filename and apply clip"
if printf '%s\n' "$out" | grep -q "PROGRESS 18 downloading"; then
  fail "progress jumped backwards on secondary stream reset"
fi
long_out=$("$ROOT/bin/wallreel" set "https://youtu.be/longvid99")
assert_contains "$long_out" "PROGRESS 10 clipping" "long/huge video should auto-clip 90s loop"
"$ROOT/bin/wallreel" delete "long-4k-anime-compilation--yt-longvid99.mp4" >/dev/null

# Verify pre-download >300 MB warning (exit 3) + stale temp cleanup on retry.
mkdir -p "$WALLREEL_VIDEOS_DIR/.wallreel.stale123"
printf 'partial' > "$WALLREEL_VIDEOS_DIR/.wallreel.stale123/raw.mp4.part"
warn_rc=0
warn_out=$(WALLREEL_WARN_SIZE_BYTES=1000 "$ROOT/bin/wallreel" set "https://youtu.be/longvid99" 2>&1) || warn_rc=$?
assert_eq "$warn_rc" "3" "should exit 3 with CONFIRM_LARGE when clip exceeds warn threshold"
assert_contains "$warn_out" "CONFIRM_LARGE" "should print CONFIRM_LARGE line"
[[ ! -e "$WALLREEL_VIDEOS_DIR/.wallreel.stale123" ]] || fail "retry/set must clean stale .wallreel.* temp dirs"
WALLREEL_WARN_SIZE_BYTES=1000 "$ROOT/bin/wallreel" set "https://youtu.be/longvid99" --confirm-large >/dev/null
"$ROOT/bin/wallreel" delete "long-4k-anime-compilation--yt-longvid99.mp4" >/dev/null
"$ROOT/bin/wallreel" apply "$expected_file" >/dev/null
cap_out=$("$ROOT/bin/wallreel" capture-frame "$expected_file" 12345)
assert_contains "$cap_out" "Captured frame at 12.345s" "capture-frame should extract exact ms position"
jq -e '.position == 12345' "$WALLREEL_STATE_DIR/mac-lock-video-pos.json" >/dev/null || fail "capture-frame should persist exact ms position"
# Verify smooth-unlock toggle round-trip + status JSON field.
"$ROOT/bin/wallreel" set-smooth-unlock off >/dev/null
jq -e '.smoothUnlock == false' <<<"$("$ROOT/bin/wallreel" status --json)" >/dev/null || fail "smoothUnlock should be false after toggle off"
"$ROOT/bin/wallreel" set-smooth-unlock on >/dev/null
jq -e '.smoothUnlock == true' <<<"$("$ROOT/bin/wallreel" status --json)" >/dev/null || fail "smoothUnlock should be true after toggle on"
# Verify set-frame accepts valid grabbed frame inside mac-lock-frames.
mkdir -p "$WALLREEL_STATE_DIR/mac-lock-frames"
head -c 6144 /dev/zero > "$WALLREEL_STATE_DIR/mac-lock-frames/.grab-test.png"
"$ROOT/bin/wallreel" set-frame "$WALLREEL_STATE_DIR/mac-lock-frames/.grab-test.png" "$expected_file" 22222 >/dev/null
jq -e '.position == 22222' "$WALLREEL_STATE_DIR/mac-lock-video-pos.json" >/dev/null || fail "set-frame should persist exact ms position"
assert_eq "$(cat "$WALLREEL_TEST_SHELL_STATE")" "$expected_file" "setVideo should receive mp4 path"
jq -e '.video | endswith("yt-vid12345.mp4")' "$WALLREEL_STATE_DIR/mac-lock-video-pos.json" >/dev/null

json=$("$ROOT/bin/wallreel" status --json)
jq -e '.videos | length == 1 and .[0].active == true and .[0].id == "vid12345" and (.[0].thumbUrl | startswith("file://"))' <<<"$json" >/dev/null || fail "unexpected status json: $json"

"$ROOT/bin/wallreel" rename "yt-vid12345" "Swiss Alps 4K" >/dev/null
renamed_file="$WALLREEL_VIDEOS_DIR/swiss-alps-4k--yt-vid12345.mp4"
[[ -f "$renamed_file" ]] || fail "rename did not move file to $renamed_file"
assert_eq "$(cat "$WALLREEL_TEST_SHELL_STATE")" "$renamed_file" "rename should update active lock video"

# Verify legacy yt-<id>.mp4 auto-renames when oEmbed JSON resolves a title.
printf 'legacy' > "$WALLREEL_VIDEOS_DIR/yt-leg99999.mp4"
printf '{"title":"Norway Fjords 4K"}\n' > "$TMP/oembed.json"
WALLREEL_OFFLINE=0 WALLREEL_OEMBED_URL="file://$TMP/oembed.json" "$ROOT/bin/wallreel" status --json >/dev/null
[[ -f "$WALLREEL_VIDEOS_DIR/norway-fjords-4k--yt-leg99999.mp4" ]] || fail "legacy yt-<id> clip should auto-rename from oEmbed title"
"$ROOT/bin/wallreel" delete "norway-fjords-4k--yt-leg99999.mp4" >/dev/null

"$ROOT/bin/wallreel" install-design >/dev/null
[[ -f "$WALLREEL_DESIGNS_DIR/OmaSora.qml" ]] || fail "install-design did not copy OmaSora.qml"

"$ROOT/bin/wallreel" clear >/dev/null
assert_eq "$(cat "$WALLREEL_TEST_SHELL_STATE")" "" "clear should reset lock video"

echo "[5/6] Testing security boundaries (URL validation, symlink protection, path traversal)..."
if "$ROOT/bin/wallreel" set "https://evil.example.com/watch?v=12345" 2>/dev/null; then
  fail "should reject non-YouTube URL"
fi
if "$ROOT/bin/wallreel" set "--exec=id" 2>/dev/null; then
  fail "should reject option injection"
fi
if "$ROOT/bin/wallreel" delete "../escape.mp4" 2>/dev/null; then
  fail "should reject path traversal"
fi

printf 'builtin' > "$TMP/builtin.mp4"
ln -s "$TMP/builtin.mp4" "$WALLREEL_VIDEOS_DIR/builtin.mp4"
if "$ROOT/bin/wallreel" delete "builtin.mp4" 2>/dev/null; then
  fail "should refuse deleting symlink"
fi
"$ROOT/bin/wallreel" delete "swiss-alps-4k--yt-vid12345.mp4" >/dev/null
[[ ! -e "$renamed_file" ]] || fail "regular file should be deleted"

# Symlinked state / cache targets must never be overwritten.
victim="$TMP/victim.txt"
printf 'keep-me' > "$victim"
ln -sf "$victim" "$WALLREEL_CACHE_DIR/titles.json"
CACHE_DIR="$WALLREEL_CACHE_DIR"
STATE_DIR="$WALLREEL_STATE_DIR"
source "$ROOT/bin/wallreel-lib.sh"
remember_title "abc123" "Should Not Write"
assert_eq "$(cat "$victim")" "keep-me" "remember_title must refuse symlinked titles.json"
rm -f "$WALLREEL_CACHE_DIR/titles.json"

ln -sf "$victim" "$WALLREEL_STATE_DIR/mac-lock-video-pos.json"
printf 'clip' > "$TMP/small.mp4"
if "$ROOT/bin/wallreel" set "$TMP/small.mp4" 2>/dev/null; then
  fail "set should refuse symlinked state file"
fi
assert_eq "$(cat "$victim")" "keep-me" "apply_video_path must refuse symlinked state file"
rm -f "$WALLREEL_STATE_DIR/mac-lock-video-pos.json"

# Oversized local file must be rejected.
if WALLREEL_MAX_OUTPUT_BYTES=2 "$ROOT/bin/wallreel" set "$TMP/small.mp4" 2>/dev/null; then
  fail "should reject oversized video file"
fi
rm -f "$WALLREEL_VIDEOS_DIR/small.mp4"

echo "[6/6] Testing missing Lock Screen Explorer error message..."
cat > "$TMP/bin/omarchy-shell" <<'EOF'
#!/bin/bash
echo "Function not found."
exit 1
EOF
chmod +x "$TMP/bin/omarchy-shell"
err_out=$("$ROOT/bin/wallreel" clear 2>&1 || true)
assert_contains "$err_out" "Lock Screen Explorer" "should report missing Lock Screen Explorer"

echo "ALL PLUGIN TESTS PASSED"
