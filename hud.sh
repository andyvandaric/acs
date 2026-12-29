#!/usr/bin/env bash
# hud.sh - Modular ANSI TUI HUD for ACS Installer / Uninstaller (Linux / macOS)
# 1:1 parity with repos/installer/hud.ps1 and tools/pipeline/hud.py.

ACS_HUD_SPINNER=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
ACS_HUD_TIPS=(
  "Tip: Run 'acs doctor --check' anytime to audit stack health."
  "Tip: Open http://localhost:20130 for the local ACS Dashboard."
  "Tip: Run 'acs update' for ticketed, SHA-256 verified upgrades."
  "Tip: Pass NO_COLOR=1 to disable ANSI styling in CI logs."
)

ACS_HUD_USE_ANSI=0
ACS_HUD_LOG_HEIGHT=6
ACS_HUD_PERCENT=0
ACS_HUD_SPIN_IDX=0
ACS_HUD_TOTAL_LOGS=0
ACS_HUD_LAST_LINES=0
ACS_HUD_START_TS=0
ACS_HUD_TIP=""
declare -a ACS_HUD_TITLES=()
declare -a ACS_HUD_STATUS=()
declare -a ACS_HUD_DETAILS=()
declare -a ACS_HUD_DURATIONS=()
declare -a ACS_HUD_START=()
declare -a ACS_HUD_LOGS=()

acs_hud_init() {
  ACS_HUD_LOG_HEIGHT="${ACS_HUD_LOG_HEIGHT:-6}"
  ACS_HUD_TITLES=("$@")
  ACS_HUD_STATUS=()
  ACS_HUD_DETAILS=()
  ACS_HUD_DURATIONS=()
  ACS_HUD_START=()
  ACS_HUD_LOGS=()
  ACS_HUD_TOTAL_LOGS=0
  ACS_HUD_PERCENT=0
  ACS_HUD_SPIN_IDX=0
  ACS_HUD_LAST_LINES=0
  ACS_HUD_START_TS="$(date +%s)"
  local tip_idx=$((RANDOM % ${#ACS_HUD_TIPS[@]}))
  ACS_HUD_TIP="${ACS_HUD_TIPS[$tip_idx]}"

  local i
  for ((i=0; i<${#ACS_HUD_TITLES[@]}; i++)); do
    ACS_HUD_STATUS[$i]="pending"
    ACS_HUD_DETAILS[$i]=""
    ACS_HUD_DURATIONS[$i]=""
    ACS_HUD_START[$i]=0
  done

  if [[ -z "${NO_COLOR:-}" && -t 1 ]]; then
    ACS_HUD_USE_ANSI=1
    printf '\n'
    printf '  \033[36m    ___    ______ _____\033[0m\n'
    printf '  \033[36m   /   |  / ____// ___/\033[0m\n'
    printf '  \033[34m  / /| | / /     \\__ \\ \033[0m\n'
    printf '  \033[34m / ___ |/ /___  ___/ / \033[0m\n'
    printf '  \033[35m/_/  |_|\\____/ /____/  \033[0m\n\n'
  else
    ACS_HUD_USE_ANSI=0
    printf '\n  ACS - Agnostic Config Suites\n\n'
  fi
}

acs_hud_log() {
  local msg="${1:-}"
  msg="$(printf '%s' "$msg" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g')"
  [[ -z "$msg" ]] && return 0
  ACS_HUD_TOTAL_LOGS=$((ACS_HUD_TOTAL_LOGS + 1))
  ACS_HUD_LOGS+=("$msg")
  while (( ${#ACS_HUD_LOGS[@]} > ACS_HUD_LOG_HEIGHT )); do
    ACS_HUD_LOGS=("${ACS_HUD_LOGS[@]:1}")
  done
  if (( ACS_HUD_USE_ANSI == 0 )); then
    printf '  %s\n' "$msg"
  fi
}

acs_hud_render() {
  (( ACS_HUD_USE_ANSI == 0 )) && return 0
  local esc=$'\033'
  if (( ACS_HUD_LAST_LINES > 0 )); then
    printf '%s[%dA' "$esc" "$ACS_HUD_LAST_LINES"
  fi
  local now elapsed bar_w filled empty bar eta_str lines=0
  now="$(date +%s)"
  elapsed=$((now - ACS_HUD_START_TS))
  bar_w=25
  filled=$(( (ACS_HUD_PERCENT * bar_w) / 100 ))
  empty=$((bar_w - filled))
  bar="$(printf '%*s' "$filled" '' | tr ' ' '#')$(printf '%*s' "$empty" '' | tr ' ' '-')"
  if (( ACS_HUD_PERCENT > 2 && ACS_HUD_PERCENT < 100 )); then
    eta_str="~$(( (elapsed * (100 - ACS_HUD_PERCENT)) / ACS_HUD_PERCENT ))s"
  elif (( ACS_HUD_PERCENT >= 100 )); then
    eta_str="0s"
  else
    eta_str="--"
  fi
  printf '  \033[36m[%s]\033[0m  %3d%%  •  Elapsed: %ds  •  ETA: %s\033[K\n' "$bar" "$ACS_HUD_PERCENT" "$elapsed" "$eta_str"
  printf '\033[K\n'
  lines=$((lines + 2))

  local spin="${ACS_HUD_SPINNER[$ACS_HUD_SPIN_IDX]}" i
  for ((i=0; i<${#ACS_HUD_TITLES[@]}; i++)); do
    local st="${ACS_HUD_STATUS[$i]}" title="${ACS_HUD_TITLES[$i]}" det="${ACS_HUD_DETAILS[$i]}" dur="${ACS_HUD_DURATIONS[$i]}"
    case "$st" in
      done)   printf '  \033[32m✓\033[0m %-44s \033[90m%s\033[0m\033[K\n' "$title" "$dur" ;;
      fail)   printf '  \033[31m✗\033[0m %-44s \033[31m%s\033[0m\033[K\n' "$title" "$dur" ;;
      active)
        if [[ -n "$det" ]]; then
          printf '  \033[33m%s\033[0m %s \033[90m(%s)\033[0m\033[K\n' "$spin" "$title" "$det"
        else
          printf '  \033[33m%s\033[0m %s\033[K\n' "$spin" "$title"
        fi
        ;;
      *)      printf '  \033[90mo %s\033[0m\033[K\n' "$title" ;;
    esac
    lines=$((lines + 1))
  done

  printf '\033[K\n'
  lines=$((lines + 1))
  local hdr=" LIVE LOG "
  (( ACS_HUD_TOTAL_LOGS > 0 )) && hdr=" LIVE LOG ($ACS_HUD_TOTAL_LOGS) "
  printf '  \033[90m+-%s--------------------------------------------------+\033[0m\033[K\n' "$hdr"
  lines=$((lines + 1))
  for ((i=0; i<ACS_HUD_LOG_HEIGHT; i++)); do
    local txt="${ACS_HUD_LOGS[$i]:-}"
    printf '  \033[90m|\033[0m %-60.60s \033[90m|\033[0m\033[K\n' "$txt"
    lines=$((lines + 1))
  done
  printf '  \033[90m+--------------------------------------------------------------+\033[0m\033[K\n'
  printf '\033[K\n'
  printf '  \033[36m%s\033[0m\033[K\n' "$ACS_HUD_TIP"
  lines=$((lines + 3))
  ACS_HUD_LAST_LINES=$lines
}

acs_hud_stage() {
  local idx="$1" st="$2" det="${3:-}" pct="${4:--1}"
  local now
  now="$(date +%s)"
  if [[ "$st" == "active" && "${ACS_HUD_START[$idx]:-0}" -eq 0 ]]; then
    ACS_HUD_START[$idx]="$now"
  fi
  if [[ ( "$st" == "done" || "$st" == "fail" ) && "${ACS_HUD_START[$idx]:-0}" -gt 0 ]]; then
    ACS_HUD_DURATIONS[$idx]="$((now - ACS_HUD_START[$idx]))s"
  fi
  ACS_HUD_STATUS[$idx]="$st"
  [[ -n "$det" ]] && ACS_HUD_DETAILS[$idx]="$det"
  (( pct >= 0 )) && ACS_HUD_PERCENT="$pct"
  if (( ACS_HUD_USE_ANSI == 1 )); then
    ACS_HUD_SPIN_IDX=$(( (ACS_HUD_SPIN_IDX + 1) % ${#ACS_HUD_SPINNER[@]} ))
    acs_hud_render
  else
    printf '  [%s] %s%s\n' "$st" "${ACS_HUD_TITLES[$idx]}" "${det:+ ($det)}"
  fi
}

acs_cleanup_stale_cache() {
  local acs_home="${1:-$HOME/.acs}"
  local lic="$acs_home/license.json"
  if [[ -f "$lic" ]] && grep -qE '"valid"[[:space:]]*:[[:space:]]*false|"license_?type"[[:space:]]*:[[:space:]]*"unknown"' "$lic" 2>/dev/null; then
    rm -f "$lic"
    acs_hud_log "Removed stale invalid license.json"
  fi
  if [[ -d "$acs_home/bin" ]]; then
    find "$acs_home/bin" -maxdepth 1 -name '*.part' -delete 2>/dev/null || true
  fi
}
