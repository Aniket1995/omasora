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
jq -e '.schemaVersion == 1 and .id == "io.github.aniket1995.omasora" and .name == "OmaSora" and (.kinds | index("bar-widget") != null) and .entryPoints.barWidget == "BarWidget.qml"' "$ROOT/manifest.json" >/dev/null
[[ -f "$ROOT/BarWidget.qml" && -x "$ROOT/bin/omasora" && -f "$ROOT/bin/omasora-lib.sh" && -f "$ROOT/designs/OmaSora.qml" ]] || fail "missing required plugin files"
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
  [[ " $* " == *"--downloader-args ffmpeg_o:-fs "* ]] || { echo "missing ffmpeg_o:-fs ceiling for clipped download" >&2; exit 1; }
else
  [[ " $* " == *"--max-filesize"* ]] || { echo "missing --max-filesize bound" >&2; exit 1; }
  [[ " $* " == *"--concurrent-fragments 1"* ]] || { echo "missing --concurrent-fragments 1" >&2; exit 1; }
fi
out=""
for ((i=1; i<=$#; i++)); do
  if [[ "${!i}" == "-o" ]]; then j=$((i+1)); out="${!j}"; fi
done
if [[ "$out" == "-" ]]; then
  echo "[download]  50.0% of 10.00MiB" >&2
  echo "[download]  10.0% of 1.00MiB" >&2
  echo "[download]  75.0% of 10.00MiB" >&2
  printf 'rawdata'
else
  echo "[download]  50.0% of 10.00MiB"
  echo "[download]  10.0% of 1.00MiB"
  echo "[download]  75.0% of 10.00MiB"
  printf 'rawdata' > "${out/%(ext)s/mp4}"
fi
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
echo "$1" > "${OMASORA_TEST_BG_LOG:-/dev/null}"
EOF

cat > "$TMP/bin/omarchy-shell" <<'EOF'
#!/bin/bash
state_file="${OMASORA_TEST_SHELL_STATE}"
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
  printf '%s' "${3:-}" > "${OMASORA_TEST_BG_LOG:-/dev/null}"
fi
EOF
chmod +x "$TMP/bin/"*

export HOME="$TMP/home"
export OMASORA_VIDEOS_DIR="$TMP/home/.config/omarchy/lock-videos"
export OMASORA_DESIGNS_DIR="$TMP/home/.config/omarchy/lock-designs"
export OMASORA_PLUGINS_DIR="$TMP/home/.config/omarchy/plugins"
export OMASORA_CACHE_DIR="$TMP/cache"
export OMASORA_STATE_DIR="$TMP/state"
export OMASORA_YTDLP="$TMP/bin/yt-dlp"
export OMASORA_FFMPEG="$TMP/bin/ffmpeg"
export OMASORA_FFPROBE="$TMP/bin/ffprobe"
export OMASORA_SHELL="$TMP/bin/omarchy-shell"
export OMASORA_BG_SET="$TMP/bin/omarchy-theme-bg-set"
export OMASORA_TEST_SHELL_STATE="$TMP/shell-video"
export OMASORA_TEST_BG_LOG="$TMP/bg-set.log"
export OMASORA_OFFLINE="1"

echo "[4/6] Testing CLI set, status --json, rename, thumbUrl, clear, delete, install-design..."
out=$("$ROOT/bin/omasora" set "https://youtu.be/vid12345")
expected_file="$OMASORA_VIDEOS_DIR/img-src-x-alpine-aerial--yt-vid12345.mp4"
assert_contains "$out" "Applied: $expected_file" "set should save descriptive filename and apply clip"
if printf '%s\n' "$out" | grep -q "PROGRESS 18 downloading"; then
  fail "progress jumped backwards on secondary stream reset"
fi
long_out=$("$ROOT/bin/omasora" set "https://youtu.be/longvid99")
assert_contains "$long_out" "PROGRESS 10 clipping" "long/huge video should auto-clip 90s loop"
"$ROOT/bin/omasora" delete "long-4k-anime-compilation--yt-longvid99.mp4" >/dev/null

# Verify pre-download >300 MB warning (exit 3) + stale temp cleanup on retry.
mkdir -p "$OMASORA_VIDEOS_DIR/.omasora.stale123"
printf 'partial' > "$OMASORA_VIDEOS_DIR/.omasora.stale123/raw.mp4.part"
warn_rc=0
warn_out=$(OMASORA_WARN_SIZE_BYTES=1000 "$ROOT/bin/omasora" set "https://youtu.be/longvid99" 2>&1) || warn_rc=$?
assert_eq "$warn_rc" "3" "should exit 3 with CONFIRM_LARGE when clip exceeds warn threshold"
assert_contains "$warn_out" "CONFIRM_LARGE" "should print CONFIRM_LARGE line"
[[ ! -e "$OMASORA_VIDEOS_DIR/.omasora.stale123" ]] || fail "retry/set must clean stale .omasora.* temp dirs"
OMASORA_WARN_SIZE_BYTES=1000 "$ROOT/bin/omasora" set "https://youtu.be/longvid99" --confirm-large >/dev/null
"$ROOT/bin/omasora" delete "long-4k-anime-compilation--yt-longvid99.mp4" >/dev/null
"$ROOT/bin/omasora" apply "$expected_file" >/dev/null
cap_out=$("$ROOT/bin/omasora" capture-frame "$expected_file" 12345)
assert_contains "$cap_out" "Captured frame at 12.345s" "capture-frame should extract exact ms position"
jq -e '.position == 12345' "$OMASORA_STATE_DIR/mac-lock-video-pos.json" >/dev/null || fail "capture-frame should persist exact ms position"
# Verify smooth-unlock toggle round-trip + status JSON field.
"$ROOT/bin/omasora" set-smooth-unlock off >/dev/null
jq -e '.smoothUnlock == false' <<<"$("$ROOT/bin/omasora" status --json)" >/dev/null || fail "smoothUnlock should be false after toggle off"
"$ROOT/bin/omasora" set-smooth-unlock on >/dev/null
jq -e '.smoothUnlock == true' <<<"$("$ROOT/bin/omasora" status --json)" >/dev/null || fail "smoothUnlock should be true after toggle on"
# Verify set-frame accepts valid grabbed frame inside mac-lock-frames.
mkdir -p "$OMASORA_STATE_DIR/mac-lock-frames"
head -c 6144 /dev/zero > "$OMASORA_STATE_DIR/mac-lock-frames/.grab-test.png"
"$ROOT/bin/omasora" set-frame "$OMASORA_STATE_DIR/mac-lock-frames/.grab-test.png" "$expected_file" 22222 >/dev/null
jq -e '.position == 22222' "$OMASORA_STATE_DIR/mac-lock-video-pos.json" >/dev/null || fail "set-frame should persist exact ms position"

# Verify live mid-transfer byte ceiling aborts clipped transfers.
cat > "$TMP/bin/yt-dlp-grow" <<'EOF'
#!/bin/bash
if [[ " $* " == *" --print "* ]]; then
  echo "grow99999"
  echo "Growing Stream"
  echo "2495"
  echo "5765470736"
  exit 0
fi
out=""
for ((i=1; i<=$#; i++)); do
  if [[ "${!i}" == "-o" ]]; then j=$((i+1)); out="${!j}"; fi
done
head -c 65536 /dev/zero > "${out/%(ext)s/mp4}"
sleep 5
EOF
chmod +x "$TMP/bin/yt-dlp-grow"
grow_out=$(OMASORA_YTDLP="$TMP/bin/yt-dlp-grow" OMASORA_MAX_DOWNLOAD_BYTES=16384 "$ROOT/bin/omasora" set "https://youtu.be/grow99999" --confirm-large 2>&1 || true)
assert_contains "$grow_out" "exceeded" "clipped transfer exceeding byte ceiling must be aborted mid-transfer"

# Verify dir_size_bytes fails closed on missing dir and failing du.
if (source "$ROOT/bin/omasora-lib.sh"; dir_size_bytes "$TMP/does-not-exist" >/dev/null 2>&1); then
  fail "dir_size_bytes must return non-zero for missing directory"
fi
mkdir -p "$TMP/fake-du-bin" "$TMP/watch-fail"
cat > "$TMP/fake-du-bin/du" <<'EOF'
#!/bin/bash
exit 1
EOF
chmod +x "$TMP/fake-du-bin/du"
if (PATH="$TMP/fake-du-bin:$PATH"; source "$ROOT/bin/omasora-lib.sh"; dir_size_bytes "$TMP/watch-fail" >/dev/null 2>&1); then
  fail "dir_size_bytes must fail closed when du exits non-zero"
fi
fail_rc=0
(PATH="$TMP/fake-du-bin:$PATH"; source "$ROOT/bin/omasora-lib.sh"; run_bounded_download "$TMP/watch-fail" 16384 5 sleep 5) || fail_rc=$?
assert_eq "$fail_rc" "126" "run_bounded_download must abort with 126 when dir size check fails"
# Verify kernel RLIMIT_FSIZE stops a burst write synchronously at <= max_bytes.
mkdir -p "$TMP/watch-rlimit"
rlimit_rc=0
(source "$ROOT/bin/omasora-lib.sh"; run_bounded_download "$TMP/watch-rlimit" 16384 5 bash -c 'head -c 65536 /dev/zero > "$1/burst.bin"' _ "$TMP/watch-rlimit" 2>/dev/null) || rlimit_rc=$?
assert_eq "$rlimit_rc" "125" "run_bounded_download must return 125 when kernel RLIMIT_FSIZE hits"
burst_sz=$(stat -c%s "$TMP/watch-rlimit/burst.bin" 2>/dev/null || echo 999999)
(( burst_sz <= 16384 )) || fail "burst write exceeded RLIMIT_FSIZE (got $burst_sz bytes)"

# Verify multi-file aggregate size exceeding max_bytes is also aborted (each file < max_bytes).
mkdir -p "$TMP/watch-multi"
multi_rc=0
(source "$ROOT/bin/omasora-lib.sh"; run_bounded_download "$TMP/watch-multi" 16384 5 bash -c 'head -c 10000 /dev/zero > "$1/a.bin"; head -c 10000 /dev/zero > "$1/b.bin"; sleep 5' _ "$TMP/watch-multi") || multi_rc=$?
assert_eq "$multi_rc" "125" "run_bounded_download must abort when aggregate directory bytes reach limit"

# Verify run_bounded_stream_download caps stdout to a single file and removes overflow.
mkdir -p "$TMP/watch-stream"
stream_rc=0
(source "$ROOT/bin/omasora-lib.sh"; run_bounded_stream_download "$TMP/watch-stream" "$TMP/watch-stream/raw.mp4" 16384 5 bash -c 'head -c 65536 /dev/zero') || stream_rc=$?
assert_eq "$stream_rc" "125" "run_bounded_stream_download must return 125 on oversized stdout"
[[ ! -e "$TMP/watch-stream/raw.mp4" ]] || fail "run_bounded_stream_download must delete oversized raw.mp4"

# Verify run_bounded_stream_download cleans up partial output on writer error and under set -e.
stream_err_rc=0
(source "$ROOT/bin/omasora-lib.sh"; run_bounded_stream_download "$TMP/watch-stream" "$TMP/watch-stream/err.mp4" 50000 5 bash -c 'printf partial; exit 23') || stream_err_rc=$?
assert_eq "$stream_err_rc" "23" "run_bounded_stream_download must preserve writer exit code"
[[ ! -e "$TMP/watch-stream/err.mp4" ]] || fail "run_bounded_stream_download must delete partial output on writer failure"

stream_sete_rc=0
bash -ec "source '$ROOT/bin/omasora-lib.sh'; run_bounded_stream_download '$TMP/watch-stream' '$TMP/watch-stream/sete.mp4' 16384 5 bash -c 'head -c 65536 /dev/zero'" || stream_sete_rc=$?
assert_eq "$stream_sete_rc" "125" "run_bounded_stream_download must return 125 under set -e"
[[ ! -e "$TMP/watch-stream/sete.mp4" ]] || fail "run_bounded_stream_download must delete overflow output even under set -e"

# Verify free-space preflight fails closed with 127 when reserve exceeds available disk or overflows int64.
mkdir -p "$TMP/watch-space"
space_rc=0
(OMASORA_MIN_FREE_BYTES=9999999999999999 source "$ROOT/bin/omasora-lib.sh"; run_bounded_download "$TMP/watch-space" 16384 5 true) || space_rc=$?
assert_eq "$space_rc" "127" "run_bounded_download must return 127 when free disk space is insufficient"

overflow_space_rc=0
(OMASORA_MIN_FREE_BYTES=9223372036854775807 source "$ROOT/bin/omasora-lib.sh"; check_free_space "$TMP/watch-space" 16384) || overflow_space_rc=$?
assert_eq "$overflow_space_rc" "1" "check_free_space must not wrap negative on INT64_MAX reserve"

# Verify failing stat in run_bounded_stream_download fails closed with 126 and deletes output.
mkdir -p "$TMP/fake-stat-bin"
cat > "$TMP/fake-stat-bin/stat" <<'EOF'
#!/bin/bash
exit 1
EOF
chmod +x "$TMP/fake-stat-bin/stat"
stat_fail_rc=0
(PATH="$TMP/fake-stat-bin:$PATH"; source "$ROOT/bin/omasora-lib.sh"; run_bounded_stream_download "$TMP/watch-stream" "$TMP/watch-stream/badstat.mp4" 1000 5 bash -c 'head -c 1000 /dev/zero') || stat_fail_rc=$?
assert_eq "$stat_fail_rc" "126" "run_bounded_stream_download must return 126 when stat fails"
[[ ! -e "$TMP/watch-stream/badstat.mp4" ]] || fail "run_bounded_stream_download must delete output when stat fails"

# Verify aborted clipped download without trailing newline never invokes ffmpeg.
cat > "$TMP/bin/yt-dlp-nonl" <<'EOF'
#!/bin/bash
if [[ " $* " == *" --print "* ]]; then
  echo "nonl12345"
  echo "No Newline Err"
  echo "2495"
  echo "1000000"
  exit 0
fi
out=""
for ((i=1; i<=$#; i++)); do
  if [[ "${!i}" == "-o" ]]; then j=$((i+1)); out="${!j}"; fi
done
printf 'partial' > "${out/%(ext)s/mp4}.part"
printf 'no-trailing-newline' >&2
exit 1
EOF
chmod +x "$TMP/bin/yt-dlp-nonl"
nonl_out=$(OMASORA_YTDLP="$TMP/bin/yt-dlp-nonl" "$ROOT/bin/omasora" set "https://youtu.be/nonl12345" --confirm-large 2>&1 || true)
assert_contains "$nonl_out" "download failed" "aborted clipped download without trailing newline must fail before ffmpeg"
if printf '%s\n' "$nonl_out" | grep -q "PROGRESS 92 optimizing"; then
  fail "aborted clipped download without trailing newline must not reach ffmpeg"
fi

# Verify ulimit -f fallback (when prlimit is absent) uses 1024-byte bash blocks.
mkdir -p "$TMP/no-prlimit-bin" "$TMP/watch-ulimit"
for cmd in bash setsid date sleep kill du df stat head cat dirname mktemp rm awk; do
  p=$(command -v "$cmd" || true)
  [[ -n "$p" ]] && ln -sf "$p" "$TMP/no-prlimit-bin/$cmd"
done
ulimit_rc=0
(PATH="$TMP/no-prlimit-bin"; source "$ROOT/bin/omasora-lib.sh"; run_bounded_download "$TMP/watch-ulimit" 16384 5 bash -c 'head -c 65536 /dev/zero > "$1/u.bin"' _ "$TMP/watch-ulimit" 2>/dev/null) || ulimit_rc=$?
assert_eq "$ulimit_rc" "125" "ulimit -f fallback must return 125 when burst hits limit"
ulimit_sz=$(stat -c%s "$TMP/watch-ulimit/u.bin" 2>/dev/null || echo 999999)
(( ulimit_sz <= 16384 )) || fail "ulimit -f fallback exceeded byte limit (got $ulimit_sz bytes)"

# Verify non-1024-aligned max_bytes without prlimit does not silently truncate valid streams.
mkdir -p "$TMP/watch-unaligned"
unaligned_rc=0
(PATH="$TMP/no-prlimit-bin"; source "$ROOT/bin/omasora-lib.sh"; run_bounded_stream_download "$TMP/watch-unaligned" "$TMP/watch-unaligned/ok.mp4" 50000 5 bash -c 'head -c 49500 /dev/zero') || unaligned_rc=$?
assert_eq "$unaligned_rc" "0" "valid 49500B stream under 50000B cap without prlimit must succeed"
assert_eq "$(stat -c%s "$TMP/watch-unaligned/ok.mp4" 2>/dev/null || echo 0)" "49500" "unaligned ulimit -f fallback must not truncate valid stream"

# Verify missing flock fails closed without deleting active temp dirs.
mkdir -p "$TMP/no-flock-bin" "$OMASORA_VIDEOS_DIR/.omasora.noflock"
for cmd in bash dirname realpath mkdir rm find stat mktemp cat printf tr sed cut awk chmod mv ln; do
  p=$(command -v "$cmd" || true)
  [[ -n "$p" ]] && ln -sf "$p" "$TMP/no-flock-bin/$cmd"
done
printf 'keep' > "$OMASORA_VIDEOS_DIR/.omasora.noflock/raw.mp4.part"
noflock_out=$(PATH="$TMP/no-flock-bin" "$ROOT/bin/omasora" set "$TMP/small.mp4" 2>&1 || true)
assert_contains "$noflock_out" "missing required tool: flock" "set must fail closed when flock is missing"
[[ -f "$OMASORA_VIDEOS_DIR/.omasora.noflock/raw.mp4.part" ]] || fail "missing flock must not trigger temp cleanup"
rm -rf "$OMASORA_VIDEOS_DIR/.omasora.noflock"

# Verify concurrent set is blocked by flock and leaves active temp dir intact.
mkdir -p "$OMASORA_VIDEOS_DIR/.omasora.active"
printf 'in-flight' > "$OMASORA_VIDEOS_DIR/.omasora.active/raw.mp4.part"
flock_out=$(bash -c 'exec 9>"$1/.omasora.lock"; flock -x 9; "$2" set "$3" 2>&1 || true' _ "$OMASORA_VIDEOS_DIR" "$ROOT/bin/omasora" "$TMP/small.mp4")
assert_contains "$flock_out" "already running" "concurrent set must be rejected by flock"
[[ -f "$OMASORA_VIDEOS_DIR/.omasora.active/raw.mp4.part" ]] || fail "locked concurrent job must not delete active temp dir"
rm -rf "$OMASORA_VIDEOS_DIR/.omasora.active"
assert_eq "$(cat "$OMASORA_TEST_SHELL_STATE")" "$expected_file" "setVideo should receive mp4 path"
jq -e '.video | endswith("yt-vid12345.mp4")' "$OMASORA_STATE_DIR/mac-lock-video-pos.json" >/dev/null

json=$("$ROOT/bin/omasora" status --json)
jq -e '.videos | length == 1 and .[0].active == true and .[0].id == "vid12345" and (.[0].thumbUrl | startswith("file://"))' <<<"$json" >/dev/null || fail "unexpected status json: $json"

"$ROOT/bin/omasora" rename "yt-vid12345" "Swiss Alps 4K" >/dev/null
renamed_file="$OMASORA_VIDEOS_DIR/swiss-alps-4k--yt-vid12345.mp4"
[[ -f "$renamed_file" ]] || fail "rename did not move file to $renamed_file"
assert_eq "$(cat "$OMASORA_TEST_SHELL_STATE")" "$renamed_file" "rename should update active lock video"

# Verify legacy yt-<id>.mp4 auto-renames when oEmbed JSON resolves a title.
printf 'legacy' > "$OMASORA_VIDEOS_DIR/yt-leg99999.mp4"
printf '{"title":"Norway Fjords 4K"}\n' > "$TMP/oembed.json"
OMASORA_OFFLINE=0 OMASORA_OEMBED_URL="file://$TMP/oembed.json" "$ROOT/bin/omasora" status --json >/dev/null
[[ -f "$OMASORA_VIDEOS_DIR/norway-fjords-4k--yt-leg99999.mp4" ]] || fail "legacy yt-<id> clip should auto-rename from oEmbed title"
"$ROOT/bin/omasora" delete "norway-fjords-4k--yt-leg99999.mp4" >/dev/null

"$ROOT/bin/omasora" install-design >/dev/null
[[ -f "$OMASORA_DESIGNS_DIR/OmaSora.qml" ]] || fail "install-design did not copy OmaSora.qml"

"$ROOT/bin/omasora" clear >/dev/null
assert_eq "$(cat "$OMASORA_TEST_SHELL_STATE")" "" "clear should reset lock video"

echo "[5/6] Testing security boundaries (URL validation, symlink protection, path traversal)..."
if "$ROOT/bin/omasora" set "https://evil.example.com/watch?v=12345" 2>/dev/null; then
  fail "should reject non-YouTube URL"
fi
if "$ROOT/bin/omasora" set "--exec=id" 2>/dev/null; then
  fail "should reject option injection"
fi
if "$ROOT/bin/omasora" delete "../escape.mp4" 2>/dev/null; then
  fail "should reject path traversal"
fi

printf 'builtin' > "$TMP/builtin.mp4"
ln -s "$TMP/builtin.mp4" "$OMASORA_VIDEOS_DIR/builtin.mp4"
if "$ROOT/bin/omasora" delete "builtin.mp4" 2>/dev/null; then
  fail "should refuse deleting symlink"
fi
"$ROOT/bin/omasora" delete "swiss-alps-4k--yt-vid12345.mp4" >/dev/null
[[ ! -e "$renamed_file" ]] || fail "regular file should be deleted"

# Symlinked state / cache targets must never be overwritten.
victim="$TMP/victim.txt"
printf 'keep-me' > "$victim"
ln -sf "$victim" "$OMASORA_CACHE_DIR/titles.json"
CACHE_DIR="$OMASORA_CACHE_DIR"
STATE_DIR="$OMASORA_STATE_DIR"
source "$ROOT/bin/omasora-lib.sh"
remember_title "abc123" "Should Not Write"
assert_eq "$(cat "$victim")" "keep-me" "remember_title must refuse symlinked titles.json"
rm -f "$OMASORA_CACHE_DIR/titles.json"

ln -sf "$victim" "$OMASORA_STATE_DIR/mac-lock-video-pos.json"
printf 'clip' > "$TMP/small.mp4"
if "$ROOT/bin/omasora" set "$TMP/small.mp4" 2>/dev/null; then
  fail "set should refuse symlinked state file"
fi
assert_eq "$(cat "$victim")" "keep-me" "apply_video_path must refuse symlinked state file"
rm -f "$OMASORA_STATE_DIR/mac-lock-video-pos.json"

# Oversized local file must be rejected.
if OMASORA_MAX_OUTPUT_BYTES=2 "$ROOT/bin/omasora" set "$TMP/small.mp4" 2>/dev/null; then
  fail "should reject oversized video file"
fi
rm -f "$OMASORA_VIDEOS_DIR/small.mp4"

echo "[6/6] Testing missing Lock Screen Explorer error message..."
cat > "$TMP/bin/omarchy-shell" <<'EOF'
#!/bin/bash
echo "Function not found."
exit 1
EOF
chmod +x "$TMP/bin/omarchy-shell"
err_out=$("$ROOT/bin/omasora" clear 2>&1 || true)
assert_contains "$err_out" "Lock Screen Explorer" "should report missing Lock Screen Explorer"

echo "ALL PLUGIN TESTS PASSED"
