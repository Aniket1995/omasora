#!/bin/bash
# Shared helpers for wallreel: sanitization, metadata, thumbnails, and lock-screen apply.

die() {
  echo "wallreel: $*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"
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

remember_title() {
  local key="$1" val
  val=$(clean_title_str "${2:-}")
  [[ -n "$key" && -n "$val" ]] || return 0
  mkdir -p "$CACHE_DIR"
  local db="$CACHE_DIR/titles.json"
  local tmp="$db.tmp.$$"
  if [[ -f "$db" ]] && jq -e 'type == "object"' "$db" >/dev/null 2>&1; then
    jq -c --arg k "$key" --arg v "$val" '. + {($k): $v}' "$db" > "$tmp" && mv -f "$tmp" "$db"
  else
    jq -cn --arg k "$key" --arg v "$val" '{($k): $v}' > "$tmp" && mv -f "$tmp" "$db"
  fi
}

fetch_oembed_title() {
  local vid="$1"
  [[ "${WALLREEL_OFFLINE:-0}" != "1" ]] || return 1
  [[ "$vid" =~ ^[A-Za-z0-9_-]{6,32}$ ]] || return 1
  local raw title
  if [[ "$OEMBED_BASE" == file://* ]]; then
    raw=$(head -c 16384 "${OEMBED_BASE#file://}" 2>/dev/null || true)
  else
    command -v curl >/dev/null 2>&1 || return 1
    raw=$(curl -fsSL --max-time 3 -- "${OEMBED_BASE}?url=https://www.youtube.com/watch?v=${vid}&format=json" 2>/dev/null | head -c 16384 || true)
  fi
  [[ -n "$raw" ]] || return 1
  title=$(clean_title_str "$(jq -r '.title // empty' <<<"$raw" 2>/dev/null || true)")
  [[ -n "$title" ]] || return 1
  printf '%s' "$title"
}

ensure_thumbnail() {
  local video_path="$1" base="$2" yt_id="${3:-}"
  mkdir -p "$CACHE_DIR"
  local thumb="$CACHE_DIR/${base}.jpg"
  if [[ ! -s "$thumb" && -n "$yt_id" && -s "$CACHE_DIR/yt-${yt_id}.jpg" ]]; then
    mv -f "$CACHE_DIR/yt-${yt_id}.jpg" "$thumb" 2>/dev/null || true
  fi
  if [[ ! -s "$thumb" ]] && command -v "$FFMPEG_CMD" >/dev/null 2>&1; then
    "$FFMPEG_CMD" -y -loglevel error -ss 1.0 -i "$video_path" -frames:v 1 -vf "scale=320:-2" -q:v 4 "$thumb" 2>/dev/null || rm -f "$thumb"
  fi
  [[ -s "$thumb" ]] && printf '%s' "$thumb" || true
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
  local pos="$STATE_DIR/mac-lock-video-pos.json"
  if command -v jq >/dev/null 2>&1; then
    jq -cn --arg v "$path" '{video:$v,position:0}' > "$pos.tmp.$$" && mv -f "$pos.tmp.$$" "$pos" || rm -f "$pos.tmp.$$"
  fi

  if command -v "$FFMPEG_CMD" >/dev/null 2>&1; then
    local frame="$STATE_DIR/mac-lock-frames/frame-$(date +%s%3N).png"
    if "$FFMPEG_CMD" -y -loglevel error -ss 0.5 -i "$path" -frames:v 1 "$frame" 2>/dev/null && [[ -s "$frame" ]]; then
      find "$STATE_DIR/mac-lock-frames" -maxdepth 1 -name 'frame-*.png' ! -path "$frame" -delete 2>/dev/null || true
      mkdir -p "$STATE_DIR/current"
      ln -nsf "$frame" "$STATE_DIR/current/background"
      if ! "$SHELL_CMD" background setInstant "$frame" >/dev/null 2>&1; then
        command -v "$BG_SET_CMD" >/dev/null 2>&1 && "$BG_SET_CMD" "$frame" >/dev/null 2>&1 || true
      fi
    else
      rm -f "$frame"
    fi
  fi

  local set_out rc=0
  set_out=$("$SHELL_CMD" lock setVideo "$path" 2>&1) || rc=$?
  if [[ $rc -ne 0 || "$set_out" == *"Function not found"* ]]; then
    die "requires Lock Screen Explorer plugin (omarchy-shell lock setVideo)"
  fi

  if [[ -f "$DESIGNS_DIR/MacOS.qml" ]]; then
    local cur_design
    cur_design=$("$SHELL_CMD" lock design 2>/dev/null || true)
    [[ "$cur_design" != "my-macos" ]] && "$SHELL_CMD" lock setDesign my-macos >/dev/null 2>&1 || true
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
  if [[ "$old_path" != "$new_path" && ! -e "$new_path" ]]; then
    mv -f -- "$old_path" "$new_path"
    local old_base="${old_name%.*}"
    [[ -s "$CACHE_DIR/${old_base}.jpg" ]] && mv -f "$CACHE_DIR/${old_base}.jpg" "$CACHE_DIR/${new_base}.jpg" 2>/dev/null || true
    if [[ "$active_path" == "$old_path" ]] && command -v "$SHELL_CMD" >/dev/null 2>&1; then
      "$SHELL_CMD" lock setVideo "$new_path" >/dev/null 2>&1 || true
      if [[ -f "$STATE_DIR/mac-lock-video-pos.json" ]] && command -v jq >/dev/null 2>&1; then
        jq -cn --arg v "$new_path" '{video:$v,position:0}' > "$STATE_DIR/mac-lock-video-pos.json.tmp" && \
          mv -f "$STATE_DIR/mac-lock-video-pos.json.tmp" "$STATE_DIR/mac-lock-video-pos.json" || true
      fi
    fi
    printf '%s' "$new_path"
    return 0
  fi
  printf '%s' "$old_path"
}
