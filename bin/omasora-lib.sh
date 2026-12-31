#!/bin/bash
# Shared helpers for omasora: sanitization, metadata, thumbnails, and lock-screen apply.

MAX_DOWNLOAD_BYTES="${OMASORA_MAX_DOWNLOAD_BYTES:-524288000}"
MAX_OUTPUT_BYTES="${OMASORA_MAX_OUTPUT_BYTES:-524288000}"
MIN_FREE_BYTES="${OMASORA_MIN_FREE_BYTES:-104857600}"
MAX_DURATION_SEC="${OMASORA_MAX_DURATION_SEC:-300}"
MAX_THUMB_BYTES="${OMASORA_MAX_THUMB_BYTES:-2097152}"
MAX_FRAME_BYTES="${OMASORA_MAX_FRAME_BYTES:-33554432}"
INFO_TIMEOUT_SEC="${OMASORA_INFO_TIMEOUT_SEC:-20}"
DOWNLOAD_TIMEOUT_SEC="${OMASORA_DOWNLOAD_TIMEOUT_SEC:-180}"
FFPROBE_TIMEOUT_SEC="${OMASORA_FFPROBE_TIMEOUT_SEC:-15}"
FFMPEG_TIMEOUT_SEC="${OMASORA_FFMPEG_TIMEOUT_SEC:-180}"
THUMB_TIMEOUT_SEC="${OMASORA_THUMB_TIMEOUT_SEC:-15}"

die() {
  echo "omasora: $*" >&2
  exit 1
}

dir_size_bytes() {
  local dir="$1"
  [[ -d "$dir" ]] || return 1
  local du_out sz
  du_out=$(du -sb -- "$dir" 2>/dev/null) || return 1
  sz="${du_out%%[[:space:]]*}"
  [[ "$sz" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "$sz"
}

check_free_space() {
  local dir="$1" required_bytes="$2"
  local reserve="${MIN_FREE_BYTES:-0}"
  [[ -d "$dir" && "$required_bytes" =~ ^[0-9]+$ && "$reserve" =~ ^[0-9]+$ ]] || return 1
  local avail
  avail=$(df -PB1 -- "$dir" 2>/dev/null | awk 'NR==2 {print $4}') || return 1
  [[ "$avail" =~ ^[0-9]+$ ]] || return 1
  # Subtract rather than add to prevent signed 64-bit overflow on huge inputs.
  (( avail >= reserve && avail - reserve >= required_bytes ))
}

# Run a download command inside its own process group with:
# 1) free-space preflight check (max_bytes + MIN_FREE_BYTES reserve),
# 2) kernel-enforced RLIMIT_FSIZE (prlimit --fsize, falling back to ulimit -f)
#    to stop runaway single-file writes synchronously,
# 3) a fail-closed total-directory byte ceiling polled every 0.02s (never treats
#    du errors as 0), and
# 4) immediate SIGKILL on breach, measurement failure, or timeout (no grace window).
# Exit codes: 124=timeout, 125=byte limit exceeded, 126=size check error, 127=low disk space.
run_bounded_download() {
  local watch_dir="$1" max_bytes="$2" max_secs="$3"; shift 3
  [[ "$max_bytes" =~ ^[0-9]+$ && "$max_secs" =~ ^[0-9]+$ ]] || return 126
  (( max_bytes > 0 && max_secs > 0 )) || return 126
  check_free_space "$watch_dir" "$max_bytes" || return 127

  local start_ts dl_pid
  start_ts=$(date +%s)
  if command -v prlimit >/dev/null 2>&1; then
    setsid prlimit --fsize="$max_bytes" -- "$@" &
    dl_pid=$!
  else
    # Bash's builtin `ulimit -f` counts 1024-byte blocks (unlike POSIX 512-byte).
    # Round up so valid files under a non-1024-aligned max_bytes are never silently truncated;
    # the watchdog and final size check still reject any file >= max_bytes with rc 125.
    local max_kb=$(( (max_bytes + 1023) / 1024 ))
    (( max_kb > 0 )) || return 126
    setsid bash -c 'ulimit -f "$1" && shift && exec "$@"' _ "$max_kb" "$@" &
    dl_pid=$!
  fi

  local abort_reason=""
  while kill -0 "$dl_pid" 2>/dev/null; do
    local sz elapsed
    if ! sz=$(dir_size_bytes "$watch_dir") || [[ ! "$sz" =~ ^[0-9]+$ ]]; then
      abort_reason="size_error"
      kill -KILL -- "-$dl_pid" 2>/dev/null || kill -KILL "$dl_pid" 2>/dev/null || true
      break
    fi
    elapsed=$(( $(date +%s) - start_ts ))
    if (( sz >= max_bytes )); then
      abort_reason="exceeded"
      kill -KILL -- "-$dl_pid" 2>/dev/null || kill -KILL "$dl_pid" 2>/dev/null || true
      break
    fi
    if (( elapsed >= max_secs )); then
      abort_reason="timeout"
      kill -KILL -- "-$dl_pid" 2>/dev/null || kill -KILL "$dl_pid" 2>/dev/null || true
      break
    fi
    sleep 0.02
  done

  local rc=0
  wait "$dl_pid" 2>/dev/null || rc=$?
  # Reap any remaining descendant processes in the session group on abort.
  if [[ -n "$abort_reason" ]]; then
    kill -KILL -- "-$dl_pid" 2>/dev/null || true
    [[ "$abort_reason" == "size_error" ]] && return 126
    [[ "$abort_reason" == "exceeded" ]] && return 125
    [[ "$abort_reason" == "timeout" ]] && return 124
  fi
  # SIGXFSZ (128 + 25 = 153) from kernel RLIMIT_FSIZE.
  (( rc == 153 )) && return 125

  # Final fail-closed check catches fast writers that exited before a poll tick.
  local final_sz
  if ! final_sz=$(dir_size_bytes "$watch_dir") || [[ ! "$final_sz" =~ ^[0-9]+$ ]]; then
    return 126
  fi
  if (( final_sz >= max_bytes )); then
    return 125
  fi
  return "$rc"
}

# Stream stdout from a single-file download command directly into dest_file
# through a synchronous byte-capping sink (head -c max_bytes+1), eliminating
# multi-file staging on unclipped transfers while still watching watch_dir.
run_bounded_stream_download() {
  local watch_dir="$1" dest_file="$2" max_bytes="$3" max_secs="$4"; shift 4
  [[ "$max_bytes" =~ ^[0-9]+$ && "$max_secs" =~ ^[0-9]+$ ]] || return 126
  (( max_bytes > 0 && max_secs > 0 )) || return 126
  check_free_space "$watch_dir" "$max_bytes" || return 127

  local cap=$(( max_bytes + 1 ))
  local rc=0
  run_bounded_download "$watch_dir" "$cap" "$max_secs" bash -c '
    dest="$1"; cap="$2"; shift 2
    "$@" | head -c "$cap" > "$dest"
    dl_rc="${PIPESTATUS[0]}"
    exit "$dl_rc"
  ' _ "$dest_file" "$cap" "$@" || rc=$?
  # Even if the writer exited 0 or SIGPIPE, reject and remove any oversized or failed output.
  if [[ -f "$dest_file" ]]; then
    local out_sz
    if ! out_sz=$(stat -c%s "$dest_file" 2>/dev/null) || [[ ! "$out_sz" =~ ^[0-9]+$ ]]; then
      rm -f -- "$dest_file"
      return 126
    fi
    if (( out_sz >= max_bytes )); then
      rm -f -- "$dest_file"
      return 125
    fi
  fi
  if (( rc != 0 )); then
    rm -f -- "$dest_file"
    return "$rc"
  fi
  return 0
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"
}

run_with_timeout() {
  local secs="$1"; shift
  if command -v timeout >/dev/null 2>&1; then
    timeout -k 3 "$secs" "$@"
  else
    "$@"
  fi
}

file_size_bytes() {
  stat -c%s "$1" 2>/dev/null || echo 0
}

refuse_symlink() {
  local target="$1"
  [[ ! -L "$target" ]] || die "refusing to follow symlink: $target"
}

sanitize_id() {
  printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9_-' | cut -c1-32
}

clean_title_str() {
  printf '%s' "${1:-}" | tr '\r\n\t' '   ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-120
}

slugify() {
  local s
  s=$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//' | cut -c1-48)
  printf '%s' "${s%-}"
}

extract_yt_id_from_name() {
  local name="${1:-}"
  if [[ "$name" =~ (^|--)yt-([A-Za-z0-9_-]{6,32})\.[A-Za-z0-9]+$ ]]; then
    printf '%s' "${BASH_REMATCH[2]}"
  fi
}

find_existing_by_id() {
  local vid="${1#yt-}"
  [[ -n "$vid" && -d "$VIDEOS_DIR" ]] || return 1
  for candidate in "$VIDEOS_DIR/yt-$vid.mp4" "$VIDEOS_DIR/"*"--yt-$vid.mp4"; do
    if [[ -s "$candidate" ]]; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  return 1
}

normalize_youtube_url() {
  local url="${1:-}"
  url="${url#"${url%%[![:space:]]*}"}"
  url="${url%"${url##*[![:space:]]}"}"
  [[ "$url" =~ ^http:// ]] && url="https://${url#http://}"
  if [[ "$url" =~ ^https://(www\.|m\.|music\.)?(youtube\.com|youtu\.be)/[A-Za-z0-9_?=\&/%.-]+$ ]]; then
    printf '%s' "$url"
    return 0
  fi
  return 1
}

extract_id_from_url() {
  local url="$1" id=""
  if [[ "$url" =~ youtu\.be/([A-Za-z0-9_-]{6,32}) ]]; then
    id="${BASH_REMATCH[1]}"
  elif [[ "$url" =~ [\?\&]v=([A-Za-z0-9_-]{6,32}) ]]; then
    id="${BASH_REMATCH[1]}"
  elif [[ "$url" =~ /(shorts|live|embed)/([A-Za-z0-9_-]{6,32}) ]]; then
    id="${BASH_REMATCH[2]}"
  fi
  sanitize_id "$id"
}

format_size() {
  awk -v b="${1:-0}" 'BEGIN {
    if (b < 1024) printf "%d B", b;
    else if (b < 104857600) printf "%.1f MB", b / 1048576.0;
    else if (b < 1073741824) printf "%.0f MB", b / 1048576.0;
    else printf "%.2f GB", b / 1073741824.0;
  }'
}

write_json_atomic() {
  local dest="$1" json_payload="$2"
  local dir
  dir=$(dirname "$dest")
  mkdir -p "$dir"
  [[ ! -L "$dir" && ! -L "$dest" ]] || return 1
  local tmp
  tmp=$(mktemp "$dir/.omasora-json.XXXXXX") || return 1
  if printf '%s\n' "$json_payload" > "$tmp" && chmod 0600 "$tmp" && mv -f -- "$tmp" "$dest"; then
    return 0
  fi
  rm -f -- "$tmp"
  return 1
}

remember_title() {
  local key="$1" val
  val=$(clean_title_str "${2:-}")
  [[ -n "$key" && -n "$val" ]] || return 0
  mkdir -p "$CACHE_DIR"
  [[ ! -L "$CACHE_DIR" ]] || return 0
  local db="$CACHE_DIR/titles.json"
  [[ ! -L "$db" ]] || return 0
  local updated
  if [[ -f "$db" ]] && jq -e 'type == "object"' "$db" >/dev/null 2>&1; then
    updated=$(jq -c --arg k "$key" --arg v "$val" '. + {($k): $v}' "$db") || return 0
  else
    updated=$(jq -cn --arg k "$key" --arg v "$val" '{($k): $v}') || return 0
  fi
  write_json_atomic "$db" "$updated" || true
}

fetch_oembed_title() {
  local vid="$1"
  [[ "${OMASORA_OFFLINE:-0}" != "1" ]] || return 1
  [[ "$vid" =~ ^[A-Za-z0-9_-]{6,32}$ ]] || return 1
  local raw title
  if [[ "$OEMBED_BASE" == file://* ]]; then
    raw=$(head -c 16384 "${OEMBED_BASE#file://}" 2>/dev/null || true)
  else
    command -v curl >/dev/null 2>&1 || return 1
    raw=$(run_with_timeout 5 curl -fsSL --max-time 3 --max-filesize 16384 -- "${OEMBED_BASE}?url=https://www.youtube.com/watch?v=${vid}&format=json" 2>/dev/null | head -c 16384 || true)
  fi
  [[ -n "$raw" ]] || return 1
  title=$(clean_title_str "$(jq -r '.title // empty' <<<"$raw" 2>/dev/null || true)")
  [[ -n "$title" ]] || return 1
  printf '%s' "$title"
}

ensure_thumbnail() {
  local video_path="$1" base="$2" yt_id="${3:-}"
  mkdir -p "$CACHE_DIR"
  [[ ! -L "$CACHE_DIR" ]] || return 0
  local thumb="$CACHE_DIR/${base}.jpg"
  [[ ! -L "$thumb" ]] || return 0
  if [[ ! -s "$thumb" && -n "$yt_id" && -f "$CACHE_DIR/yt-${yt_id}.jpg" && ! -L "$CACHE_DIR/yt-${yt_id}.jpg" ]]; then
    mv -f -- "$CACHE_DIR/yt-${yt_id}.jpg" "$thumb" 2>/dev/null || true
  fi
  if [[ ! -s "$thumb" ]] && command -v "$FFMPEG_CMD" >/dev/null 2>&1; then
    local tmp
    tmp=$(mktemp --suffix=.jpg "$CACHE_DIR/.thumb.XXXXXX") || return 0
    if run_with_timeout "$THUMB_TIMEOUT_SEC" "$FFMPEG_CMD" -nostdin -y -loglevel error -ss 1.0 -i "$video_path" \
        -frames:v 1 -update 1 -vf "scale=320:-2" -q:v 4 -fs "$MAX_THUMB_BYTES" -f image2 "$tmp" 2>/dev/null \
        && [[ -s "$tmp" && ! -L "$tmp" ]] \
        && (( $(file_size_bytes "$tmp") <= MAX_THUMB_BYTES )); then
      chmod 0644 "$tmp"
      mv -f -- "$tmp" "$thumb" 2>/dev/null || rm -f -- "$tmp"
    else
      rm -f -- "$tmp"
    fi
  fi
  [[ -s "$thumb" && ! -L "$thumb" ]] && printf '%s' "$thumb" || true
}

apply_frame_file() {
  local tmp_frame="$1" ext="${2:-jpg}"
  [[ -s "$tmp_frame" && ! -L "$tmp_frame" ]] || { rm -f -- "$tmp_frame"; return 1; }
  local sz
  sz=$(file_size_bytes "$tmp_frame")
  (( sz >= 4096 && sz <= MAX_FRAME_BYTES )) || { rm -f -- "$tmp_frame"; return 1; }
  local frames_dir="$STATE_DIR/mac-lock-frames"
  local frame="$frames_dir/frame-$(date +%s%3N).${ext}"
  [[ ! -L "$frame" ]] || { rm -f -- "$tmp_frame"; return 1; }
  chmod 0644 "$tmp_frame"
  mv -f -- "$tmp_frame" "$frame"
  find "$frames_dir" -maxdepth 1 -type f \( -name 'frame-*.png' -o -name 'frame-*.jpg' \) ! -path "$frame" -delete 2>/dev/null || true
  mkdir -p "$STATE_DIR/current"
  ln -nsf "$frame" "$STATE_DIR/current/background"
  if ! "$SHELL_CMD" background setInstant "$frame" >/dev/null 2>&1; then
    command -v "$BG_SET_CMD" >/dev/null 2>&1 && "$BG_SET_CMD" "$frame" >/dev/null 2>&1 || true
  fi
  return 0
}

extract_and_apply_frame() {
  local path="$1" pos_sec="${2:-0.5}"
  [[ -f "$path" && ! -L "$path" ]] || return 1
  command -v "$FFMPEG_CMD" >/dev/null 2>&1 || return 1
  mkdir -p "$STATE_DIR" "$STATE_DIR/mac-lock-frames"
  [[ ! -L "$STATE_DIR" && ! -L "$STATE_DIR/mac-lock-frames" ]] || return 1
  local frames_dir="$STATE_DIR/mac-lock-frames"
  local tmp_frame
  tmp_frame=$(mktemp --suffix=.jpg "$frames_dir/.frame.XXXXXX") || return 1
  # Fast high-quality JPEG (~5x faster than PNG encoding on 1080p/4K).
  if run_with_timeout "$THUMB_TIMEOUT_SEC" "$FFMPEG_CMD" -nostdin -hwaccel auto -y -loglevel error \
      -ss "$pos_sec" -i "$path" -frames:v 1 -update 1 -q:v 2 -fs "$MAX_FRAME_BYTES" -f image2 "$tmp_frame" 2>/dev/null; then
    apply_frame_file "$tmp_frame" "jpg" && return 0
  fi
  rm -f -- "$tmp_frame"
  # Retry without -hwaccel if GPU decode isn't available in this environment.
  tmp_frame=$(mktemp --suffix=.jpg "$frames_dir/.frame.XXXXXX") || return 1
  if run_with_timeout "$THUMB_TIMEOUT_SEC" "$FFMPEG_CMD" -nostdin -y -loglevel error \
      -ss "$pos_sec" -i "$path" -frames:v 1 -update 1 -q:v 2 -fs "$MAX_FRAME_BYTES" -f image2 "$tmp_frame" 2>/dev/null; then
    apply_frame_file "$tmp_frame" "jpg" && return 0
  fi
  rm -f -- "$tmp_frame"
  return 1
}

apply_video_path() {
  local path="${1:-}"
  require_cmd "$SHELL_CMD"

  if [[ -z "$path" ]]; then
    local out rc=0
    out=$("$SHELL_CMD" lock setVideo "" 2>&1) || rc=$?
    if [[ $rc -ne 0 || "$out" == *"Function not found"* ]]; then
      die "requires Lock Screen Explorer plugin (omarchy-shell lock setVideo)"
    fi
    echo "Cleared lock wallpaper"
    return 0
  fi

  [[ -f "$path" ]] || die "video file not found: $path"
  mkdir -p "$STATE_DIR" "$STATE_DIR/mac-lock-frames"
  [[ ! -L "$STATE_DIR" && ! -L "$STATE_DIR/mac-lock-frames" ]] || die "refusing to use symlinked state directory"
  local pos="$STATE_DIR/mac-lock-video-pos.json"
  if command -v jq >/dev/null 2>&1; then
    local payload
    payload=$(jq -cn --arg v "$path" '{video:$v,position:0}')
    write_json_atomic "$pos" "$payload" || die "refusing to overwrite unsafe state file: $pos"
  fi

  extract_and_apply_frame "$path" "0.5" || true

  local set_out rc=0
  set_out=$("$SHELL_CMD" lock setVideo "$path" 2>&1) || rc=$?
  if [[ $rc -ne 0 || "$set_out" == *"Function not found"* ]]; then
    die "requires Lock Screen Explorer plugin (omarchy-shell lock setVideo)"
  fi

  if [[ -f "$DESIGNS_DIR/OmaSora.qml" ]]; then
    local cur_design
    cur_design=$("$SHELL_CMD" lock design 2>/dev/null || true)
    [[ "$cur_design" != "my-omasora" ]] && "$SHELL_CMD" lock setDesign my-omasora >/dev/null 2>&1 || true
  fi
  echo "Applied: $path"
}

resolve_local_target() {
  local target="${1:-}"
  [[ -n "$target" ]] || return 1
  if [[ "$target" != */* && "$target" != *".."* ]]; then
    [[ -e "$VIDEOS_DIR/$target" ]] && { printf '%s' "$VIDEOS_DIR/$target"; return 0; }
    local found
    found=$(find_existing_by_id "$target" || true)
    [[ -n "$found" ]] && { printf '%s' "$found"; return 0; }
  elif [[ -f "$target" ]]; then
    local real_target real_dir
    real_target=$(realpath "$target" 2>/dev/null || true)
    real_dir=$(realpath -m "$VIDEOS_DIR" 2>/dev/null || true)
    if [[ -n "$real_target" && "$real_target" == "$real_dir/"* ]]; then
      printf '%s' "$real_target"
      return 0
    fi
  fi
  return 1
}

rename_video_file() {
  local old_path="$1" new_label="$2" active_path="${3:-}"
  [[ -f "$old_path" && ! -L "$old_path" ]] || return 1
  local old_name ext yt_id slug new_base new_path
  old_name=$(basename "$old_path")
  ext="${old_name##*.}"
  yt_id=$(extract_yt_id_from_name "$old_name")
  slug=$(slugify "$new_label")
  [[ -n "$slug" ]] || return 1
  if [[ -n "$yt_id" ]]; then
    new_base="${slug}--yt-${yt_id}"
    remember_title "$yt_id" "$new_label"
  else
    new_base="$slug"
    remember_title "file:${new_base}.${ext}" "$new_label"
  fi
  new_path="$VIDEOS_DIR/${new_base}.${ext}"
  if [[ "$old_path" != "$new_path" && ! -e "$new_path" && ! -L "$new_path" ]]; then
    mv -f -- "$old_path" "$new_path"
    local old_base="${old_name%.*}"
    [[ -f "$CACHE_DIR/${old_base}.jpg" && ! -L "$CACHE_DIR/${old_base}.jpg" && ! -L "$CACHE_DIR/${new_base}.jpg" ]] && \
      mv -f -- "$CACHE_DIR/${old_base}.jpg" "$CACHE_DIR/${new_base}.jpg" 2>/dev/null || true
    if [[ "$active_path" == "$old_path" ]] && command -v "$SHELL_CMD" >/dev/null 2>&1; then
      "$SHELL_CMD" lock setVideo "$new_path" >/dev/null 2>&1 || true
      if [[ -f "$STATE_DIR/mac-lock-video-pos.json" ]] && command -v jq >/dev/null 2>&1; then
        local payload
        payload=$(jq -cn --arg v "$new_path" '{video:$v,position:0}')
        write_json_atomic "$STATE_DIR/mac-lock-video-pos.json" "$payload" || true
      fi
    fi
    printf '%s' "$new_path"
    return 0
  fi
  printf '%s' "$old_path"
}
