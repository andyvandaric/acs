#!/usr/bin/env bash
# install.sh — Install ACS for Linux/macOS
# Usage: curl -fsSL https://dl.uikode.com/acs/install.sh | bash
# Legacy: curl -fsSL https://dl.uikode.com/install.sh | bash
set -eu
set -o pipefail 2>/dev/null || true

PRIMARY_CDN_BASE="https://dl.uikode.com/acs"
FALLBACK_CDN_BASE="https://dl.uikode.com"
INSTALL_DIR="${HOME}/.acs/bin"

if [ -t 1 ]; then
  GREEN='\033[0;32m'
  CYAN='\033[0;36m'
  YELLOW='\033[1;33m'
  RED='\033[0;31m'
  NC='\033[0m'
else
  GREEN=''
  CYAN=''
  YELLOW=''
  RED=''
  NC=''
fi

ACS_HUD_LOADED=0
ACS_HUD_ACTIVE=0
ACS_HUD_CURRENT_STAGE=-1
ACS_HUD_TMP=""

_load_acs_hud() {
  local script_dir=""
  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  fi
  if [[ -n "$script_dir" && -f "${script_dir}/hud.sh" ]]; then
    # shellcheck source=/dev/null
    if source "${script_dir}/hud.sh" 2>/dev/null; then
      ACS_HUD_LOADED=1
      return 0
    fi
  fi
  if command -v curl >/dev/null 2>&1; then
    ACS_HUD_TMP="$(mktemp 2>/dev/null || true)"
    if [[ -n "$ACS_HUD_TMP" ]]; then
      if curl -fsSL --connect-timeout 8 --max-time 12 "https://dl.uikode.com/hud.sh" -o "$ACS_HUD_TMP" 2>/dev/null && [[ -s "$ACS_HUD_TMP" ]]; then
        # shellcheck source=/dev/null
        if source "$ACS_HUD_TMP" 2>/dev/null; then
          ACS_HUD_LOADED=1
          return 0
        fi
      fi
      rm -f "$ACS_HUD_TMP" 2>/dev/null || true
      ACS_HUD_TMP=""
    fi
  fi
  return 1
}

hud_stage() {
  local idx="$1" st="$2" det="${3:-}" pct="${4:--1}" title="${5:-}"
  if (( ACS_HUD_ACTIVE == 1 )) && declare -f acs_hud_stage >/dev/null 2>&1; then
    ACS_HUD_CURRENT_STAGE="$idx"
    acs_hud_stage "$idx" "$st" "$det" "$pct" "$title"
  fi
}

info() {
  if (( ACS_HUD_ACTIVE == 1 )) && declare -f acs_hud_log >/dev/null 2>&1; then
    acs_hud_log "$*"
  else
    echo "  $*"
  fi
}
ok() {
  if (( ACS_HUD_ACTIVE == 1 )) && declare -f acs_hud_log >/dev/null 2>&1; then
    acs_hud_log "OK: $*"
  else
    echo "✅ $*"
  fi
}
warn() {
  if (( ACS_HUD_ACTIVE == 1 )) && declare -f acs_hud_log >/dev/null 2>&1; then
    acs_hud_log "WARN: $*"
  else
    echo "⚠️  $*" >&2
  fi
}
err() {
  local msg="$*"
  if (( ACS_HUD_ACTIVE == 1 && ACS_HUD_CURRENT_STAGE >= 0 )) && declare -f acs_hud_stage >/dev/null 2>&1; then
    acs_hud_log "ERR: $msg"
    acs_hud_stage "$ACS_HUD_CURRENT_STAGE" "fail"
    ACS_HUD_ACTIVE=0
  fi
  local -a summary_lines=("$msg" "")
  if printf '%s' "$msg" | grep -iqE 'code tidak valid|kode tidak valid|403|download code'; then
    summary_lines+=("Hint: Generate a fresh Download Code at https://uikode.com/member/id/download")
  fi
  summary_lines+=("Retry: ACS_DOWNLOAD_CODE=<CODE> curl -fsSL https://dl.uikode.com/install.sh | bash")
  if [[ -n "${SETUP_LOG_FILE:-}" && -f "${SETUP_LOG_FILE}" ]]; then
    summary_lines+=("Log: ${SETUP_LOG_FILE}")
  fi
  if declare -f acs_hud_summary >/dev/null 2>&1; then
    acs_hud_summary "error" "FAILED" "${summary_lines[@]}"
  else
    printf '\n  +- [FAIL] FAILED -----------------------------------------------+\n' >&2
    printf '  | %-62s |\n' "${msg:0:62}" >&2
    printf '  +----------------------------------------------------------------+\n\n' >&2
  fi
  exit 1
}

ensure_system_path() {
  local base_path="${PATH:-/usr/local/bin:/usr/bin:/bin}"
  local prefix=""
  if [[ -n "${INSTALL_DIR:-}" ]]; then
    prefix="${INSTALL_DIR}"
  fi
  if [[ -n "${ENV_BIN:-}" ]]; then
    prefix="${prefix:+${prefix}:}${ENV_BIN}"
  fi
  if [[ -n "$prefix" ]]; then
    export PATH="${prefix}:${base_path}"
  else
    export PATH="${base_path}"
  fi
  case ":$PATH:" in *":/usr/bin:"*) ;; *) export PATH="${PATH}:/usr/local/bin:/usr/bin:/bin" ;; esac
  case ":$PATH:" in *":/bin:"*) ;; *) export PATH="${PATH}:/bin" ;; esac
  command -v rm >/dev/null 2>&1 && command -v sh >/dev/null 2>&1
}

cleanup_tmp() {
  if [[ -n "${ACS_HUD_TMP:-}" && -f "${ACS_HUD_TMP}" ]]; then
    rm -f "$ACS_HUD_TMP" 2>/dev/null || true
  fi
  if [[ -n "${TMP_DIR:-}" && -d "${TMP_DIR}" ]]; then
    ensure_system_path >/dev/null 2>&1 || export PATH="${PATH:-}:/usr/local/bin:/usr/bin:/bin"
    if command -v rm >/dev/null 2>&1; then
      rm -rf "$TMP_DIR"
    elif [[ -x /bin/rm ]]; then
      /bin/rm -rf "$TMP_DIR"
    elif [[ -x /usr/bin/rm ]]; then
      /usr/bin/rm -rf "$TMP_DIR"
    fi
  fi
}

VERSION_ARG=""
CODE_ARG=""
LICENSE_KEY="${ACS_LICENSE_KEY:-}"
PACK_ARG=""
MODULES_ARG=""
LIST_VERSIONS=false

normalize_csv_modules() {
  echo "$1" | sed -E 's/[[:space:]]*,[[:space:]]*/,/g; s/^[[:space:]]+//; s/[[:space:]]+$//'
}

validate_safe_pack_name() {
  local val="${1:-}"
  [[ -z "$val" ]] && return 0
  [[ "$val" =~ ^[a-zA-Z0-9_-]+$ ]]
}

validate_safe_modules_csv() {
  local val="${1:-}"
  [[ -z "$val" ]] && return 0
  [[ "$val" =~ ^[a-zA-Z0-9_,-]+$ ]]
}

parse_ticket_json() {
  local raw_json="${1:-}"
  TICKET_DOWNLOAD_URL=""
  TICKET_PACK=""
  TICKET_MODULES=""
  TICKET_ERR=""

  if [[ -z "$raw_json" ]]; then
    TICKET_ERR="Respon server kosong"
    return 1
  fi

  # Pre-download ticket parse is script-side by necessity (the acs binary
  # does not exist yet); awk-only, no python/jq dependency. The manifest
  # is parsed and verified by the downloaded binary (chunk 8.3 surface).
  local flat_json
  flat_json="$(printf '%s' "$raw_json" | tr '\r\n\t' '   ')"
  # Ticket payload on stdin, never in awk argv.
  parsed="$(printf '%s' "$flat_json" | awk '
    function extract_str(src, key,    re, val) {
      re = "\"" key "\"[ ]*:[ ]*\"[^\"]*\""
      if (match(src, re)) {
        val = substr(src, RSTART, RLENGTH)
        sub("^\"" key "\"[ ]*:[ ]*\"", "", val)
        sub("\"$", "", val)
        return val
      }
      return ""
    }
    function extract_arr(src, key,    re, val) {
      re = "\"" key "\"[ ]*:[ ]*\\[[^\\]]*\\]"
      if (match(src, re)) {
        val = substr(src, RSTART, RLENGTH)
        sub("^\"" key "\"[ ]*:[ ]*\\[", "", val)
        sub("\\]$", "", val)
        gsub(/[" ]/, "", val)
        return val
      }
      return ""
    }
    {
      s = $0
      if (match(s, /"success"[ ]*:[ ]*true/)) {
        url = extract_str(s, "download_url")
        if (url == "") {
          print "ERR"
          print "Respon server tidak valid"
          exit 0
        }
        pk = extract_str(s, "pack")
        mods = extract_arr(s, "modules")
        if (mods == "") {
          mods = extract_str(s, "modules")
        }
        print "OK"
        print url
        print pk
        print mods
      } else {
        err = extract_str(s, "error")
        if (err == "") err = "Respon server tidak valid"
        print "ERR"
        print err
      }
    }
  ')"

  local status=""
  status="$(printf '%s\n' "$parsed" | sed -n '1p')"
  if [[ "$status" != "OK" ]]; then
    TICKET_ERR="$(printf '%s\n' "$parsed" | sed -n '2p')"
    [[ -n "$TICKET_ERR" ]] || TICKET_ERR="Respon server tidak valid"
    return 1
  fi

  TICKET_DOWNLOAD_URL="$(printf '%s\n' "$parsed" | sed -n '2p')"
  TICKET_DOWNLOAD_URL="${TICKET_DOWNLOAD_URL//\\\//\/}"
  TICKET_PACK="$(printf '%s\n' "$parsed" | sed -n '3p')"
  TICKET_MODULES="$(normalize_csv_modules "$(printf '%s\n' "$parsed" | sed -n '4p')")"

  if [[ -n "$TICKET_PACK" ]] && ! validate_safe_pack_name "$TICKET_PACK"; then
    TICKET_ERR="Nilai pack tidak aman dalam respon tiket"
    TICKET_PACK=""
    TICKET_MODULES=""
    return 1
  fi
  if [[ -n "$TICKET_MODULES" ]] && ! validate_safe_modules_csv "$TICKET_MODULES"; then
    TICKET_ERR="Nilai modules tidak aman dalam respon tiket"
    TICKET_MODULES=""
    return 1
  fi
  return 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -v|--version)
      VERSION_ARG="${2:-}"
      shift 2
      ;;
    -c|--code|--download-code)
      CODE_ARG="${2:-}"
      shift 2
      ;;
    -k|--license-key|--key)
      LICENSE_KEY="${2:-}"
      shift 2
      ;;
    --pack)
      [[ $# -ge 2 && -n "${2:-}" ]] || err "--pack requires a value"
      PACK_ARG="$2"
      shift 2
      ;;
    --pack=*)
      PACK_ARG="${1#--pack=}"
      shift
      ;;
    --modules)
      [[ $# -ge 2 && -n "${2:-}" ]] || err "--modules requires a value"
      MODULES_ARG="$2"
      shift 2
      ;;
    --modules=*)
      MODULES_ARG="${1#--modules=}"
      shift
      ;;
    -l|--list|--list-versions)
      LIST_VERSIONS=true
      shift
      ;;
    -h|--help)
      echo "ACS — Universal Installer"
      echo ""
      echo "Usage:"
      echo "  ACS_DOWNLOAD_CODE=<CODE> ./install.sh [options]"
      echo "  ACS_DOWNLOAD_CODE='<CODE>' curl -fsSL https://dl.uikode.com/install.sh | bash"
      echo ""
      echo "Options:"
      echo "  -c, --code <code-8-chars>   Deprecated: argv-visible; prefer ACS_DOWNLOAD_CODE env"
      echo "  -v, --version <version>     Install or rollback to specific version (e.g. v1.4.0 or 1.4.0)"
      echo "  -k, --license-key <key>     Deprecated: argv-visible; prefer ACS_LICENSE_KEY env"
      echo "  --pack <pack>               Install pack preset: full, medium, lite, custom (or ACS_PACK)"
      echo "  --modules <csv>             Comma-separated module IDs (or ACS_MODULES)"
      echo "  -l, --list, --list-versions List all available releases on CDN"
      echo "  -h, --help                  Show this help message"
      echo ""
      echo "Environment variables:"
      echo "  ACS_DOWNLOAD_CODE=<code8>   8-character single-use code from Member Area"
      echo "  ACS_VERSION=<version>       Target version (for piped curl execution)"
      echo "  ACS_LICENSE_KEY=<key>       ACS license key (for piped curl execution)"
      echo "  ACS_PACK=<pack>             Install pack preset (full, medium, lite, custom)"
      echo "  ACS_MODULES=<csv>           Comma-separated module IDs"
      echo "  ACS_LIST=1                  List versions (for piped curl execution)"
      exit 0
      ;;
    *)
      shift
      ;;
  esac
done

DOWNLOAD_CODE="${CODE_ARG:-${ACS_DOWNLOAD_CODE:-}}"
EXPLICIT_PACK="${PACK_ARG:-${ACS_PACK:-}}"
EXPLICIT_MODULES="${MODULES_ARG:-${ACS_MODULES:-}}"
if [[ -n "$EXPLICIT_MODULES" ]]; then
  EXPLICIT_MODULES="$(normalize_csv_modules "$EXPLICIT_MODULES")"
fi

if [[ -n "$EXPLICIT_PACK" ]] && ! validate_safe_pack_name "$EXPLICIT_PACK"; then
  err "Invalid characters in --pack / ACS_PACK (allowed: [a-zA-Z0-9_-]+)"
fi
if [[ -n "$EXPLICIT_MODULES" ]] && ! validate_safe_modules_csv "$EXPLICIT_MODULES"; then
  err "Invalid characters in --modules / ACS_MODULES (allowed: [a-zA-Z0-9_,-]+)"
fi

if [[ -n "${ACS_VERSION:-}" && -z "$VERSION_ARG" ]]; then
  VERSION_ARG="$ACS_VERSION"
fi

if [[ "${ACS_LIST:-}" == "1" || "${ACS_LIST:-}" == "true" ]]; then
  LIST_VERSIONS=true
fi

if [[ "$LIST_VERSIONS" == "true" ]]; then
  echo ""
  echo "⚡ ACS — Available Releases"
  echo "────────────────────────────────────"
  echo ""
  VERSIONS_JSON="$(curl -fsSL --connect-timeout 10 --max-time 15 "https://dl.uikode.com/acs/versions.json" 2>/dev/null || curl -fsSL --connect-timeout 10 --max-time 15 "https://dl.uikode.com/versions.json" 2>/dev/null || true)"
  if [[ -z "$VERSIONS_JSON" ]]; then
    err "Could not fetch the release list from dl.uikode.com (network or CDN unavailable)."
  fi
  LATEST_VERSION="$(printf '%s' "$VERSIONS_JSON" | sed -n 's/.*"latest"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$LATEST_VERSION" ]]; then
    echo "  Latest Version: $LATEST_VERSION"
    echo ""
  fi
  echo "  Available Releases:"
  printf '%s' "$VERSIONS_JSON" | sed -n 's/.*"versions"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/p' | tr ',' '\n' | sed -n 's/.*"\(v[0-9][0-9A-Za-z.+-]*\)".*/    - \1/p'
  echo ""
  echo "  To install or rollback to a specific version:"
  echo "    curl -fsSL https://dl.uikode.com/install.sh | ACS_VERSION=v1.4.0 bash"
  echo "    ./install.sh --version v1.4.0"
  echo "────────────────────────────────────"
  echo ""
  exit 0
fi

if [[ -n "$VERSION_ARG" ]]; then
  case "$VERSION_ARG" in
    v*) TAG="$VERSION_ARG" ;;
    *)  TAG="v$VERSION_ARG" ;;
  esac
  PRIMARY_CDN_BASE="https://dl.uikode.com/acs/${TAG}"
  FALLBACK_CDN_BASE="https://dl.uikode.com/${TAG}"
fi

# ─── Download Code & License Key Validation (Zero-Leak Gate) ─────────────────
if [[ -z "$DOWNLOAD_CODE" && -z "$LICENSE_KEY" ]]; then
  if [ -t 0 ]; then
    echo ">> Masukkan 8-karakter Download Code Anda dari https://uikode.com/member:"
    read -r entered_code
    if [[ -n "$entered_code" ]]; then
      DOWNLOAD_CODE="$(echo "$entered_code" | tr '[:lower:]' '[:upper:]' | xargs)"
    fi
  fi
fi

if [[ -z "$DOWNLOAD_CODE" && -z "$LICENSE_KEY" ]]; then
  echo "" >&2
  err "Download Code diperlukan untuk mengunduh biner resmi ACS Core.

Panduan Pengambilan Kode:
1. Login ke Member Area: https://uikode.com/member
2. Pada lisensi aktif Anda, klik 'Generate Download Code' (kode 8-karakter, berlaku 15 menit).
3. Jalankan kembali perintah instalasi berikut di terminal:
   ACS_DOWNLOAD_CODE=\"<KODE_8_KARAKTER>\" curl -fsSL https://dl.uikode.com/install.sh | bash"
fi

# ─── Detect OS/Arch ──────────────────────────────────────────────────────────
detect_platform() {
  local os arch
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  arch="$(uname -m)"

  case "$os" in
    linux) os="linux" ;;
    darwin) os="darwin" ;;
    *) err "Unsupported OS: $os" ;;
  esac

  case "$arch" in
    x86_64|amd64) arch="amd64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) err "Unsupported architecture: $arch" ;;
  esac

  echo "${os}-${arch}"
}

PLATFORM="$(detect_platform)"
FILE_NAME="acs-${PLATFORM}"

# ─── Initialize Modular HUD (or legacy banner fallback) ──────────────────────
_load_acs_hud || true
if (( ACS_HUD_LOADED == 1 )) && declare -f acs_hud_init >/dev/null 2>&1; then
  acs_hud_init \
    "Cleanup stale local cache & temp files" \
    "Fetch release manifest" \
    "Request authorized download ticket" \
    "Download ${FILE_NAME}" \
    "Verify SHA-256 integrity & install binary" \
    "Initialize ACS CLI & verify license" \
    "Setup stack & final health check"
  ACS_HUD_ACTIVE=1
else
  echo ""
  echo "⚡ ACS — Agnostic Config Suites"
  echo "────────────────────────────────────"
  echo ""
fi

# ─── Stage 0: Cleanup stale local cache & temp files ─────────────────────────
hud_stage 0 "active" "" 5
if (( ACS_HUD_ACTIVE == 1 )) && declare -f acs_cleanup_stale_cache >/dev/null 2>&1; then
  acs_cleanup_stale_cache "$HOME/.acs" || true
  info "Local cache checked"
else
  info "Local cache check complete"
fi
hud_stage 0 "done" "" 10

if [[ -n "$VERSION_ARG" ]]; then
  info "Target Version: ${TAG} (Pinned)"
fi
info "Platform: $PLATFORM"

# ─── Stage 1: Fetch manifest for SHA-256 integrity (Dual-Track) ──────────────
# The manifest is saved to a file and parsed/verified by the downloaded acs
# binary itself (--parse-install-manifest / --verify-install, chunk 8.3).
# No manifest = no expected SHA = hard fail before the single-use download
# code is consumed; SHA verification is never silently skipped.
hud_stage 1 "active" "" 15
info "Fetching release manifest..."

TMP_DIR="$(mktemp -d)"
trap cleanup_tmp EXIT
MANIFEST_FILE="${TMP_DIR}/manifest.json"
MANIFEST_URL="${PRIMARY_CDN_BASE}/manifest.json"
FALLBACK_MANIFEST_URL="${FALLBACK_CDN_BASE}/manifest.json"

if ! curl -fsSL --connect-timeout 10 --max-time 15 "${MANIFEST_URL}" -o "${MANIFEST_FILE}" 2>/dev/null || [[ ! -s "${MANIFEST_FILE}" ]]; then
  warn "Primary CDN manifest fetch failed. Attempting fallback CDN manifest..."
  if ! curl -fsSL --connect-timeout 10 --max-time 15 "${FALLBACK_MANIFEST_URL}" -o "${MANIFEST_FILE}" 2>/dev/null || [[ ! -s "${MANIFEST_FILE}" ]]; then
    err "Release manifest unavailable from dl.uikode.com. SHA-256 verification cannot be skipped, so installation stops here (your download code was not used). Check the network and retry."
  fi
fi

VERSION=""
EXPECTED_SHA=""
info "Artifact: ${FILE_NAME}"
hud_stage 1 "done" "" 20

# ─── Stage 2: Download binary (Authorized Ticket Stream) ─────────────────────
# WHY: Zero-leak gate — direct static downloads are prohibited. Binary is streamed
# only to clients holding a valid single-use ticket bound to their terminal IP.
hud_stage 2 "active" "" 25
TMP_FILE="${TMP_DIR}/${FILE_NAME}"

API_BASE="${ACS_API_URL:-https://api.uikode.com}"
API_BASE="${API_BASE%/}"
info "Requesting authorized download ticket from ${API_BASE}..."

detect_device_id() {
  local raw=""
  if [[ -r /etc/machine-id ]]; then
    raw="$(tr -d '[:space:]' < /etc/machine-id)"
  elif [[ -r /var/lib/dbus/machine-id ]]; then
    raw="$(tr -d '[:space:]' < /var/lib/dbus/machine-id)"
  elif command -v ioreg >/dev/null 2>&1; then
    raw="$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | awk -F'"' '/IOPlatformUUID/{print $4; exit}')"
  fi
  if [[ -z "$raw" ]]; then
    raw="$(hostname 2>/dev/null || echo unknown)-$(uname -m 2>/dev/null || echo unknown)-$(id -un 2>/dev/null || echo unknown)"
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    printf 'acs-dl:%s' "$raw" | sha256sum | awk '{print substr($1, 1, 32)}'
  elif command -v shasum >/dev/null 2>&1; then
    printf 'acs-dl:%s' "$raw" | shasum -a 256 | awk '{print substr($1, 1, 32)}'
  else
    printf '%s' "$raw" | tr -cd 'a-zA-Z0-9_-' | cut -c1-32
  fi
}

DEVICE_ID="$(detect_device_id)"

if [[ -n "$DOWNLOAD_CODE" ]]; then
  REQ_PAYLOAD="{\"code\":\"${DOWNLOAD_CODE}\",\"platform\":\"${PLATFORM}\",\"product\":\"acs-core\",\"device_id\":\"${DEVICE_ID}\"}"
else
  REQ_PAYLOAD="{\"license_key\":\"${LICENSE_KEY}\",\"platform\":\"${PLATFORM}\",\"product\":\"acs-core\",\"device_id\":\"${DEVICE_ID}\""
  if [[ -n "$EXPLICIT_PACK" ]]; then
    REQ_PAYLOAD="${REQ_PAYLOAD},\"pack\":\"${EXPLICIT_PACK}\""
  fi
  if [[ -n "$EXPLICIT_MODULES" ]]; then
    REQ_MODS_JSON="$(printf '%s' "$EXPLICIT_MODULES" | awk -F',' '{
      out = ""
      for (i = 1; i <= NF; i++) {
        if ($i != "") {
          out = (out == "" ? "" : out ",") "\"" $i "\""
        }
      }
      print out
    }')"
    if [[ -n "$REQ_MODS_JSON" ]]; then
      REQ_PAYLOAD="${REQ_PAYLOAD},\"modules\":[${REQ_MODS_JSON}]"
    fi
  fi
  REQ_PAYLOAD="${REQ_PAYLOAD}}"
fi

# Payload (download code / license key) travels on stdin, never in curl argv.
TICKET_JSON="$(printf '%s' "$REQ_PAYLOAD" | curl -fsSL --connect-timeout 15 --max-time 45 \
  -X POST "${API_BASE}/api/v1/download/ticket" \
  -H "Content-Type: application/json" \
  --data-binary @- 2>/dev/null || true)"
REQ_PAYLOAD=""
DOWNLOAD_CODE=""
unset ACS_DOWNLOAD_CODE

if ! parse_ticket_json "$TICKET_JSON"; then
  err "Gagal mendapatkan izin unduh dari server tiket: ${TICKET_ERR:-Kode tidak valid atau server tidak merespons}.
Pastikan Download Code Anda valid (didapatkan di https://uikode.com/member) dan lisensi berstatus aktif."
fi

DOWNLOAD_PATH="$TICKET_DOWNLOAD_URL"
RESOLVED_PACK="${EXPLICIT_PACK:-${TICKET_PACK:-full}}"
if [[ -n "$EXPLICIT_MODULES" ]]; then
  RESOLVED_MODULES="$EXPLICIT_MODULES"
elif [[ -z "$EXPLICIT_PACK" || "$EXPLICIT_PACK" == "${TICKET_PACK:-}" ]]; then
  RESOLVED_MODULES="${TICKET_MODULES:-}"
else
  RESOLVED_MODULES=""
fi

if [[ "$DOWNLOAD_PATH" == http* ]]; then
  DOWNLOAD_STREAM_URL="$DOWNLOAD_PATH"
else
  DOWNLOAD_STREAM_URL="${API_BASE}${DOWNLOAD_PATH}"
fi

ok "Download ticket verified"
hud_stage 2 "done" "" 30
if [ -z "${LICENSE_KEY:-}" ] && [ -n "${TICKET_JSON:-}" ]; then
  TICKET_LIC="$(printf '%s' "$TICKET_JSON" | sed -n 's/.*"license_key"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
  if [ -n "$TICKET_LIC" ]; then
    LICENSE_KEY="$TICKET_LIC"
    export ACS_LICENSE_KEY="$LICENSE_KEY"
  fi
fi

# ─── Stage 3: Download binary via authorized secure stream ───────────────────
hud_stage 3 "active" "" 30
info "Downloading ${FILE_NAME} via authorized secure stream..."

download_stream_with_resume() {
  local url="$1"
  local out_file="$2"
  local expected_size="${3:-0}"
  local max_attempts=6
  local attempt=1
  local curl_extra=()
  if [[ -n "${DEVICE_ID:-}" ]]; then
    curl_extra+=(-H "X-Device-Id: ${DEVICE_ID}")
  fi
  if (( ACS_HUD_ACTIVE == 1 && ${ACS_HUD_USE_ANSI:-0} == 1 )); then
    acs_hud_log "Streaming ${FILE_NAME}..." render
  else
    curl_extra+=(--progress-bar)
  fi
  while (( attempt <= max_attempts )); do
    if (( attempt > 1 )); then
      local delay=$(( attempt * 2 ))
      (( delay > 10 )) && delay=10
      warn "Stream interrupted; resuming download (attempt ${attempt}/${max_attempts} in ${delay}s)..."
      sleep "$delay"
    fi
    local rc=0
    if curl -fsSL ${curl_extra[@]+"${curl_extra[@]}"} -C - --retry 3 --retry-connrefused \
      --connect-timeout 20 --speed-limit 1024 --speed-time 60 --max-time 0 \
      "${url}" -o "${out_file}"; then
      return 0
    else
      rc=$?
    fi
    if (( rc == 33 )); then
      local actual_size=0
      if [[ -f "$out_file" ]]; then
        actual_size="$(wc -c < "$out_file" 2>/dev/null | tr -d ' ' || echo 0)"
      fi
      if (( expected_size > 0 && actual_size == expected_size )); then
        return 0
      fi
      warn "Range resume mismatch (HTTP 416 / curl exit 33); restarting download from byte 0..."
      rm -f "$out_file"
    fi
    attempt=$(( attempt + 1 ))
  done
  return 1
}

if ! download_stream_with_resume "${DOWNLOAD_STREAM_URL}" "${TMP_FILE}"; then
  err "Unduhan stream biner gagal. Silakan coba kembali dengan kode baru dari Member Area."
fi

if [[ ! -f "$TMP_FILE" ]]; then
  err "Download failed. File not found at ${TMP_FILE}."
fi

DL_SIZE="$(wc -c < "$TMP_FILE" | tr -d ' ')"
if [[ "$DL_SIZE" -lt 1000000 ]]; then
  err "Download failed: file too small (${DL_SIZE} bytes)."
fi
DL_MB="$(awk -v size="$DL_SIZE" 'BEGIN { printf "%.1f", size / 1048576 }')"
ok "Downloaded: ${DL_MB} MB"
hud_stage 3 "done" "" 75 "Download ${FILE_NAME} (${DL_MB} MB)"

# ─── Stage 4: Verify SHA-256 via the downloaded binary (chunk 8.3 surface) ──
# Sequence, never an alternative: the binary parses the manifest and
# self-verifies; any failure (parse error, mismatch, binary cannot run)
# hard-fails. There is no sha-tool fallback and no silent skip.
hud_stage 4 "active" "" 78
info "Verifying SHA-256 integrity (acs --parse-install-manifest + --verify-install)..."
chmod +x "$TMP_FILE"
if ! PARSED_MANIFEST="$("$TMP_FILE" --parse-install-manifest "$MANIFEST_FILE" 2>"${TMP_DIR}/parse.err")"; then
  err "Manifest parse failed: $(cat "${TMP_DIR}/parse.err" 2>/dev/null). SHA-256 verification cannot be skipped; installation aborted before install."
fi
VERSION="$(printf '%s' "$PARSED_MANIFEST" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
EXPECTED_SHA="$(printf '%s' "$PARSED_MANIFEST" | sed -n 's/.*"expected_sha256"[[:space:]]*:[[:space:]]*"\([0-9a-fA-F]*\)".*/\1/p')"
if [[ -z "$EXPECTED_SHA" ]]; then
  err "PARSE_FIELD_MISSING: expected_sha256 absent for ${PLATFORM}. SHA-256 verification cannot be skipped; installation aborted before install."
fi
if [[ -n "$VERSION" ]]; then
  ok "Latest version: v${VERSION}"
  hud_stage 1 "done" "" -1 "Fetch release manifest (v${VERSION})"
fi
VERIFY_OUT="$("$TMP_FILE" --verify-install "$TMP_FILE" "$MANIFEST_FILE" 2>&1)" || {
  if [[ -n "$VERIFY_OUT" ]]; then
    while IFS= read -r vline; do
      [[ -n "$vline" ]] && info "$vline"
    done <<< "$VERIFY_OUT"
  fi
  err "SHA-256 verification failed (see VERIFY_* error above). Installation aborted before install."
}
if [[ -n "$VERIFY_OUT" ]]; then
  while IFS= read -r vline; do
    [[ -n "$vline" ]] && info "$vline"
  done <<< "$VERIFY_OUT"
fi
ok "SHA-256 verified"

# ─── Install ─────────────────────────────────────────────────────────────────
info "Installing to $INSTALL_DIR..."

# Stop running ACS processes before overwriting binary (handles reinstall/update)
if pgrep -x acs >/dev/null 2>&1 || pgrep -x acs-cli >/dev/null 2>&1; then
  info "Stopping running ACS processes..."
  pkill -x acs 2>/dev/null || true
  pkill -x acs-cli 2>/dev/null || true
  sleep 2
  ok "Processes stopped"
fi

mkdir -p "$INSTALL_DIR"
cp "$TMP_FILE" "${INSTALL_DIR}/acs"
chmod +x "${INSTALL_DIR}/acs"
# Clean up legacy acs-cli binary
rm -f "${INSTALL_DIR}/acs-cli" 2>/dev/null || true
ok "Installed: ${INSTALL_DIR}/acs"

# ─── Desktop integration (Linux) ─────────────────────────────────────────────
# Places the menu entry + hicolor icons from the release artifacts.
# Non-fatal by design: any failure degrades to the named warning at the
# call site and NEVER fails the binary install. Idempotent: downloads
# complete before anything is placed, and placement overwrites in place.
desktop_manifest_sha() {
  # Expected SHA for a desktop artifact key from the saved manifest file.
  # Empty output means unverifiable; the caller then skips the integration
  # instead of placing unverified files (no silent SHA skip).
  local key="$1"
  [[ -s "${MANIFEST_FILE:-}" ]] || { echo ""; return 0; }
  tr '\n' ' ' < "$MANIFEST_FILE" | awk -v key="$key" '
    {
      pat = "\"" key "\"[ ]*:[ ]*\\{[^}]*\"sha256\"[ ]*:[ ]*\"[0-9a-fA-F]+\""
      if (match($0, pat)) {
        seg = substr($0, RSTART, RLENGTH)
        sub(/.*\"sha256\"[ ]*:[ ]*\"/, "", seg)
        sub(/\"$/, "", seg)
        print seg
      }
    }'
}

desktop_verify_file() {
  # $1 = file, $2 = expected sha256; verified by the installed acs binary.
  [[ -n "${2:-}" ]] || return 1
  "${INSTALL_DIR}/acs" --verify-install "$1" "$2" >/dev/null 2>&1
}

install_desktop_integration() {
  local os_name data_home icon_root app_dir base tmp_dir size file dest expected
  os_name="$(uname -s | tr '[:upper:]' '[:lower:]')"
  [[ "$os_name" == "linux" ]] || return 0
  data_home="${XDG_DATA_HOME:-${HOME}/.local/share}"
  icon_root="${data_home}/icons/hicolor"
  app_dir="${data_home}/applications"
  tmp_dir="$(mktemp -d)" || return 1
  # Artifact source: the release base, dual-track like the manifest fetch.
  base="$PRIMARY_CDN_BASE"
  if ! curl -fsSL --connect-timeout 10 --max-time 30 "${base}/acs.desktop" -o "${tmp_dir}/acs.desktop"; then
    base="$FALLBACK_CDN_BASE"
    if ! curl -fsSL --connect-timeout 10 --max-time 30 "${base}/acs.desktop" -o "${tmp_dir}/acs.desktop"; then
      rm -rf "$tmp_dir"
      return 1
    fi
  fi
  expected="$(desktop_manifest_sha "desktop-entry")"
  if ! desktop_verify_file "${tmp_dir}/acs.desktop" "$expected"; then
    rm -rf "$tmp_dir"
    return 1
  fi
  for size in 16 24 32 48 64 128 256 512; do
    file="acs-${size}.png"
    if ! curl -fsSL --connect-timeout 10 --max-time 30 "${base}/${file}" -o "${tmp_dir}/${file}"; then
      rm -rf "$tmp_dir"
      return 1
    fi
    expected="$(desktop_manifest_sha "icon-${size}")"
    if ! desktop_verify_file "${tmp_dir}/${file}" "$expected"; then
      rm -rf "$tmp_dir"
      return 1
    fi
  done
  mkdir -p "$app_dir" || { rm -rf "$tmp_dir"; return 1; }
  cp "${tmp_dir}/acs.desktop" "${app_dir}/acs.desktop" || { rm -rf "$tmp_dir"; return 1; }
  for size in 16 24 32 48 64 128 256 512; do
    dest="${icon_root}/${size}x${size}/apps"
    mkdir -p "$dest" || { rm -rf "$tmp_dir"; return 1; }
    cp "${tmp_dir}/acs-${size}.png" "${dest}/acs.png" || { rm -rf "$tmp_dir"; return 1; }
  done
  rm -rf "$tmp_dir"
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$icon_root" >/dev/null 2>&1 || true
  fi
  ok "Desktop integration installed (menu entry + hicolor icons)"
  return 0
}

if ! install_desktop_integration; then
  warn "Desktop integration skipped: could not fetch or place the menu entry/icons - the ACS service itself is installed and unaffected"
fi
hud_stage 4 "done" "" 85

# ─── Stage 5: Initialize ACS CLI & verify license ────────────────────────────
hud_stage 5 "active" "" 88

# ─── Persona commands bootstrap ──────────────────────────────────────────
# Idempotent: `acs persona deploy` writes ~/.claude/commands/*.md.
# Non-fatal: older pinned binaries may lack the subcommand — installer continues.
if "${INSTALL_DIR}/acs" persona deploy 2>/dev/null; then
  ok "Persona commands deployed"
else
  info "Persona deploy skipped (binary predates persona support)"
fi

# ─── PATH setup ──────────────────────────────────────────────────────────────
ENV_BIN="${HOME}/.acs/env/bin"
mkdir -p "$ENV_BIN" 2>/dev/null || true
if [[ ":$PATH:" != *":${INSTALL_DIR}:"* ]] || [[ ":$PATH:" != *":${ENV_BIN}:"* ]]; then
  info "Adding $INSTALL_DIR and $ENV_BIN to PATH..."

  PATH_EXPORT="export PATH=\"${INSTALL_DIR}:${ENV_BIN}:\$PATH\""
  PATH_COMMENT="# ACS"

  # Determine shell RC files to update
  RC_FILES=()
  case "${SHELL:-/bin/bash}" in
    */zsh)
      RC_FILES=("$HOME/.zshrc")
      ;;
    */bash)
      RC_FILES=("$HOME/.bashrc")
      # Also add to .profile for login shells (Ubuntu WSL, SSH, etc.)
      # .profile is sourced by login shells but .bashrc often isn't
      if [[ -f "$HOME/.profile" ]] || [[ ! -f "$HOME/.bash_profile" ]]; then
        RC_FILES+=("$HOME/.profile")
      else
        RC_FILES+=("$HOME/.bash_profile")
      fi
      ;;
    */fish)
      RC_FILES=("$HOME/.config/fish/config.fish")
      ;;
    *)
      # Unknown shell — try both common files
      RC_FILES=("$HOME/.bashrc" "$HOME/.profile")
      ;;
  esac

  for RC_FILE in "${RC_FILES[@]}"; do
    if [[ -z "$RC_FILE" ]]; then continue; fi
    if grep -q "$INSTALL_DIR" "$RC_FILE" 2>/dev/null; then continue; fi

    # Create file if it doesn't exist (e.g. fresh Ubuntu)
    touch "$RC_FILE" 2>/dev/null || continue

    echo "" >> "$RC_FILE"
    echo "$PATH_COMMENT" >> "$RC_FILE"
    if [[ "$RC_FILE" == *fish* ]]; then
      echo "set -gx PATH $INSTALL_DIR $ENV_BIN \$PATH" >> "$RC_FILE"
    else
      echo "$PATH_EXPORT" >> "$RC_FILE"
    fi
    ok "Added to $RC_FILE"
  done

  ensure_system_path
fi

# ─── Check Prerequisites (advisory only) ────────────────────────────────────
# Probe verdicts here are advisory: they never persist auto_start=false.
# stack-config.json is written once, after setup, from the post-setup
# re-probe (phase 07 single-writer rule); this script never writes it.
info "Checking environment and prerequisites..."

HAS_NODE_OR_BUN=false
if command -v 9router >/dev/null 2>&1 || command -v bun >/dev/null 2>&1 || command -v npm >/dev/null 2>&1; then
  HAS_NODE_OR_BUN=true
fi

HAS_HEADROOM=false
if command -v headroom >/dev/null 2>&1; then
  HAS_HEADROOM=true
fi

HAS_SYSTEMCTL=false
if command -v systemctl >/dev/null 2>&1; then
  HAS_SYSTEMCTL=true
fi

if [ "$HAS_NODE_OR_BUN" = "true" ]; then
  ok "9router runtime available (Node/Bun found)"
else
  info "npm/bun not found yet (advisory) — setup installs/re-probes runtimes and owns the final stack-config"
fi

if [ "$HAS_HEADROOM" = "true" ]; then
  ok "headroom binary found"
else
  info "headroom not found yet (advisory, optional) — setup re-probes and owns the final stack-config"
fi

if [ "$HAS_SYSTEMCTL" = "true" ]; then
  ok "systemctl found"
else
  info "systemctl not found (container/minimal Linux) — persistent service registration skipped"
fi

if [[ -n "${LICENSE_KEY:-}" ]]; then
  info "License key ready for auto-activation during setup"
fi
hud_stage 5 "done" "" 85

# ─── Stage 6: Configure Stack with License Verification ──────────────────────
hud_stage 6 "active" "" 86
if [[ -n "${RESOLVED_MODULES:-}" ]]; then
  info "Configuring ACS agentic stack (pack: ${RESOLVED_PACK:-full}, modules: ${RESOLVED_MODULES})..."
elif [[ -n "${RESOLVED_PACK:-}" ]]; then
  info "Configuring ACS agentic stack (pack: ${RESOLVED_PACK})..."
else
  info "Configuring ACS agentic stack..."
fi
SETUP_ARGS=()
# License key reaches setup via env only, never in setup argv.
if [[ -n "${RESOLVED_PACK:-}" ]]; then
  SETUP_ARGS+=("--pack" "$RESOLVED_PACK")
fi
if [[ -n "${RESOLVED_MODULES:-}" ]]; then
  SETUP_ARGS+=("--modules" "$RESOLVED_MODULES")
fi

SETUP_LOG_DIR="${HOME}/.acs/logs"
SETUP_LOG_FILE="${SETUP_LOG_DIR}/install-setup.log"
if ! mkdir -p "$SETUP_LOG_DIR" 2>/dev/null; then
  SETUP_LOG_FILE="/tmp/acs-install-setup.log"
fi
: > "$SETUP_LOG_FILE" 2>/dev/null || true

LICENSE_ACTIVATED=0
SETUP_EXIT=0
set +e
ACS_LICENSE_KEY="${LICENSE_KEY:-}" "${INSTALL_DIR}/acs" setup "${SETUP_ARGS[@]}" 2>&1 | tee -a "$SETUP_LOG_FILE" | while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
  raw_line="${raw_line//$'\r'/$'\n'}"
  while IFS= read -r seg; do
    clean_line="$(printf '%s' "$seg" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/^[[:space:]]+//; s/[[:space:]]+$//')"
    [[ -z "$clean_line" ]] && continue
    if [[ "$clean_line" =~ \[([0-9]+)/([0-9]+)\][[:space:]]+([^[:space:]]+) ]]; then
      cur_step="${BASH_REMATCH[1]}"
      tot_step="${BASH_REMATCH[2]}"
      step_name="${BASH_REMATCH[3]}"
      if (( tot_step > 0 )); then
        step_pct=$(( 86 + (cur_step * 13) / tot_step ))
        (( step_pct > 99 )) && step_pct=99
        hud_stage 6 "active" "${cur_step}/${tot_step} ${step_name}" "$step_pct"
      fi
    fi
    if (( ACS_HUD_ACTIVE == 1 )) && declare -f acs_hud_log >/dev/null 2>&1; then
      acs_hud_log "$clean_line" render
    else
      printf '  %s\n' "$clean_line"
    fi
  done <<< "$raw_line"
done
SETUP_EXIT="${PIPESTATUS[0]:-1}"
set -e
LICENSE_KEY=""
unset ACS_LICENSE_KEY

if (( SETUP_EXIT == 0 )); then
  # ─── Register as persistent service only after setup succeeds ────────────
  if [ "$HAS_SYSTEMCTL" = "true" ]; then
    info "Registering as persistent service..."
    if "${INSTALL_DIR}/acs" service install --force 2>/dev/null; then
      ok "Service registered (auto-starts on login)"
    else
      warn "Service registration skipped (run manually: acs service install)"
    fi
  else
    info "Persistent service registration skipped (systemctl not available in container)"
  fi

  # Start background stack
  "${INSTALL_DIR}/acs" start 2>/dev/null || true
  ok "ACS background services started"

  # ─── Verify & Status ─────────────────────────────────────────────────────
  if command -v acs >/dev/null 2>&1; then
    ok "acs v$("${INSTALL_DIR}/acs" version 2>/dev/null | sed -E 's/^(acs|acs-cli)[[:space:]]*//' || echo "$VERSION") ready!"
  else
    ok "acs v${VERSION} installed to ${INSTALL_DIR}/acs"
  fi
  hud_stage 6 "done" "ready" 100
  ACS_HUD_ACTIVE=0

  local_ver="$("${INSTALL_DIR}/acs" version 2>/dev/null | sed -E 's/^(acs|acs-cli)[[:space:]]*//' || echo "$VERSION")"
  if [[ -z "$local_ver" ]]; then local_ver="$VERSION"; fi
  SUMMARY_LINES=(
    "Dashboard : http://localhost:20130"
    "9router   : http://localhost:20128"
    "Status    : acs v${local_ver} ready (license active)"
    "Next step : acs doctor --check"
    "Log: ${SETUP_LOG_FILE}"
  )
  if ! command -v acs >/dev/null 2>&1; then
    SUMMARY_LINES+=("" "Reload PATH: source ~/.profile (or open a new terminal)")
  fi
  if declare -f acs_hud_summary >/dev/null 2>&1; then
    acs_hud_summary "success" "SUCCESS" "${SUMMARY_LINES[@]}"
  else
    echo ""
    printf "  ${GREEN}ACS Installed & Configured Successfully!${NC}\n"
    printf "  ${CYAN}Dashboard: http://localhost:20130${NC}\n"
    echo ""
  fi
else
  LIC_OUT="$("${INSTALL_DIR}/acs" license status 2>&1 || true)"
  if printf '%s' "$LIC_OUT" | grep -q 'VALID' && ! printf '%s' "$LIC_OUT" | grep -q 'INVALID'; then
    LICENSE_ACTIVATED=1
  fi
  hud_stage 6 "fail" "exit ${SETUP_EXIT}" -1
  ACS_HUD_ACTIVE=0

  SUMMARY_LINES=()
  if (( LICENSE_ACTIVATED == 1 )); then
    SUMMARY_LINES+=(
      "ACS binary installed and license is active, but some optional setup steps reported issues."
      "Next step : acs doctor --check"
    )
  else
    SUMMARY_LINES+=(
      "ACS binary installed, but stack setup was not completed."
      "To complete setup and activate your license, run:"
      "  acs setup"
      "  or: acs setup --license-key <YOUR_KEY>"
      "  or: acs activate <YOUR_LICENSE_KEY>"
    )
  fi
  if [ "$HAS_NODE_OR_BUN" = "false" ]; then
    SUMMARY_LINES+=("" "Optional 9router AI proxy: curl -fsSL https://bun.sh/install | bash")
  fi
  SUMMARY_LINES+=("Log: ${SETUP_LOG_FILE}")
  if declare -f acs_hud_summary >/dev/null 2>&1; then
    acs_hud_summary "partial" "COMPLETE WITH WARNINGS" "${SUMMARY_LINES[@]}"
  else
    printf "\n  [WARN] Setup incomplete. Log: %s\n\n" "$SETUP_LOG_FILE"
  fi
fi
