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

_acs_hud_repeat() {
  local ch="$1" count="$2" out="" i
  for ((i=0; i<count; i++)); do out+="$ch"; done
  printf '%s' "$out"
}

_acs_hud_width() {
  local w="${COLUMNS:-}"
  if [[ -z "$w" ]] || ! [[ "$w" =~ ^[0-9]+$ ]] || (( w <= 0 )); then
    w="$(tput cols 2>/dev/null || echo 80)"
  fi
  if ! [[ "$w" =~ ^[0-9]+$ ]] || (( w < 40 )); then
    w=80
  fi
  printf '%s' "$w"
}

_acs_hud_trunc() {
  local txt="$1" max_len="$2"
  if (( max_len <= 0 )); then
    printf '%s' ""
  elif (( ${#txt} <= max_len )); then
    printf '%s' "$txt"
  elif (( max_len <= 3 )); then
    printf '%s' "${txt:0:$max_len}"
  else
    printf '%s...' "${txt:0:$((max_len - 3))}"
  fi
}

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

  if [[ -z "${NO_COLOR:-}" && ( -t 1 || "${ACS_HUD_FORCE_ANSI:-}" == "1" ) ]]; then
    ACS_HUD_USE_ANSI=1
    printf '\n'
    printf '  \033[36m    ___    ______ _____\033[0m\n'
    printf '  \033[36m   /   |  / ____// ___/\033[0m\n'
    printf '  \033[34m  / /| | / /     \\__ \\ \033[0m\n'
    printf '  \033[34m / ___ |/ /___  ___/ / \033[0m\n'
    printf '  \033[35m/_/  |_|\\____/ /____/  \033[0m\n'
    printf '  \033[1;37mAgnostic Config Suites  •  Sovereign Multi-Agent Stack\033[0m\n\n'
  else
    ACS_HUD_USE_ANSI=0
    printf '\n  ACS - Agnostic Config Suites\n\n'
  fi
}

acs_hud_log() {
  local msg="${1:-}" do_render="${2:-}"
  msg="$(printf '%s' "$msg" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr '\r\n' '  ' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  [[ -z "$msg" ]] && return 0
  ACS_HUD_TOTAL_LOGS=$((ACS_HUD_TOTAL_LOGS + 1))
  ACS_HUD_LOGS+=("$msg")
  while (( ${#ACS_HUD_LOGS[@]} > ACS_HUD_LOG_HEIGHT )); do
    ACS_HUD_LOGS=("${ACS_HUD_LOGS[@]:1}")
  done
  if (( ACS_HUD_USE_ANSI == 0 )); then
    printf '  %s\n' "$msg"
  elif [[ "$do_render" == "render" ]]; then
    ACS_HUD_SPIN_IDX=$(( (ACS_HUD_SPIN_IDX + 1) % ${#ACS_HUD_SPINNER[@]} ))
    acs_hud_render
  fi
}

acs_hud_render() {
  (( ACS_HUD_USE_ANSI == 0 )) && return 0
  local esc=$'\033'
  if (( ACS_HUD_LAST_LINES > 0 )); then
    printf '%s[%dA\r%s[J' "$esc" "$ACS_HUD_LAST_LINES" "$esc"
  fi
  local term_w max_line_w
  term_w="$(_acs_hud_width)"
  max_line_w=$((term_w - 1))
  (( max_line_w < 39 )) && max_line_w=39
  local box_tl="+" box_tr="+" box_bl="+" box_br="+" box_h="-" box_v="|"
  local bar_full="#" bar_empty="-"
  if [[ "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" =~ [Uu][Tt][Ff]-?8 ]]; then
    box_tl="┌"; box_tr="┐"; box_bl="└"; box_br="┘"; box_h="─"; box_v="│"
    bar_full="█"; bar_empty="░"
  fi
  local now elapsed bar_w filled empty filled_str empty_str eta_str lines=0
  now="$(date +%s)"
  elapsed=$((now - ACS_HUD_START_TS))
  bar_w=$((max_line_w - 44))
  (( bar_w > 25 )) && bar_w=25
  (( bar_w < 10 )) && bar_w=10
  filled=$(( (ACS_HUD_PERCENT * bar_w) / 100 ))
  empty=$((bar_w - filled))
  filled_str="$(_acs_hud_repeat "$bar_full" "$filled")"
  empty_str="$(_acs_hud_repeat "$bar_empty" "$empty")"
  if (( ACS_HUD_PERCENT > 2 && ACS_HUD_PERCENT < 100 )); then
    eta_str="~$(( (elapsed * (100 - ACS_HUD_PERCENT)) / ACS_HUD_PERCENT ))s"
  elif (( ACS_HUD_PERCENT >= 100 )); then
    eta_str="0s"
  else
    eta_str="--"
  fi
  printf '  \033[36m[%s\033[90m%s\033[36m]\033[0m  \033[1;37m%3d%%\033[0m  \033[90m•\033[0m  Elapsed: %ds  \033[90m•\033[0m  ETA: %s\033[K\n' "$filled_str" "$empty_str" "$ACS_HUD_PERCENT" "$elapsed" "$eta_str"
  printf '\033[K\n'
  lines=$((lines + 2))

  local spin="${ACS_HUD_SPINNER[$ACS_HUD_SPIN_IDX]}" i title_col
  title_col=$((max_line_w - 12))
  (( title_col > 50 )) && title_col=50
  (( title_col < 20 )) && title_col=20
  for ((i=0; i<${#ACS_HUD_TITLES[@]}; i++)); do
    local st="${ACS_HUD_STATUS[$i]}" title="${ACS_HUD_TITLES[$i]}" det="${ACS_HUD_DETAILS[$i]}" dur="${ACS_HUD_DURATIONS[$i]}"
    local title_disp
    title_disp="$(_acs_hud_trunc "$title" "$title_col")"
    case "$st" in
      done)   printf '  \033[32m✓\033[0m %-*s \033[90m%s\033[0m\033[K\n' "$title_col" "$title_disp" "$dur" ;;
      fail)   printf '  \033[31m✗\033[0m %-*s \033[31m%s\033[0m\033[K\n' "$title_col" "$title_disp" "$dur" ;;
      active)
        local active_title avail_title avail_det det_disp
        avail_title=$((max_line_w - 6))
        (( avail_title < 12 )) && avail_title=12
        active_title="$(_acs_hud_trunc "$title" "$avail_title")"
        if [[ -n "$det" ]]; then
          avail_det=$((max_line_w - (4 + ${#active_title} + 3)))
          if (( avail_det > 4 )); then
            det_disp="$(_acs_hud_trunc "$det" "$avail_det")"
            printf '  \033[33m%s\033[0m \033[1;37m%s\033[0m \033[90m(%s)\033[0m\033[K\n' "$spin" "$active_title" "$det_disp"
          else
            printf '  \033[33m%s\033[0m \033[1;37m%s\033[0m\033[K\n' "$spin" "$active_title"
          fi
        else
          printf '  \033[33m%s\033[0m \033[1;37m%s\033[0m\033[K\n' "$spin" "$active_title"
        fi
        ;;
      *)
        local pend_title
        pend_title="$(_acs_hud_trunc "$title" "$((max_line_w > 16 ? max_line_w - 4 : 12))")"
        printf '  \033[90mo %s\033[0m\033[K\n' "$pend_title"
        ;;
    esac
    lines=$((lines + 1))
  done

  printf '\033[K\n'
  lines=$((lines + 1))
  local box_w=$((max_line_w - 4))
  (( box_w > 64 )) && box_w=64
  (( box_w < 20 )) && box_w=20
  local inner_w=$((box_w - 2))
  local hdr=" LIVE LOG "
  (( ACS_HUD_TOTAL_LOGS > 0 )) && hdr=" LIVE LOG ($ACS_HUD_TOTAL_LOGS) "
  hdr="$(_acs_hud_trunc "$hdr" "$inner_w")"
  local pad=$((box_w - ${#hdr} - 1))
  (( pad < 1 )) && pad=1
  printf '  \033[90m%s%s%s%s%s\033[0m\033[K\n' "$box_tl" "$box_h" "$hdr" "$(_acs_hud_repeat "$box_h" "$pad")" "$box_tr"
  lines=$((lines + 1))
  for ((i=0; i<ACS_HUD_LOG_HEIGHT; i++)); do
    local txt="${ACS_HUD_LOGS[$i]:-}"
    txt="$(_acs_hud_trunc "$txt" "$inner_w")"
    printf '  \033[90m%s\033[0m \033[1;37m%-*s\033[0m \033[90m%s\033[0m\033[K\n' "$box_v" "$inner_w" "$txt" "$box_v"
    lines=$((lines + 1))
  done
  printf '  \033[90m%s%s%s\033[0m\033[K\n' "$box_bl" "$(_acs_hud_repeat "$box_h" "$box_w")" "$box_br"
  printf '\033[K\n'
  local tip_disp
  tip_disp="$(_acs_hud_trunc "$ACS_HUD_TIP" "$((max_line_w > 18 ? max_line_w - 2 : 16))")"
  printf '  \033[36m%s\033[0m\033[K\n' "$tip_disp"
  lines=$((lines + 3))
  ACS_HUD_LAST_LINES=$lines
}

acs_hud_stage() {
  local idx="$1" st="$2" det="${3:-}" pct="${4:--1}" new_title="${5:-}"
  local now
  now="$(date +%s)"
  [[ -n "$new_title" ]] && ACS_HUD_TITLES[$idx]="$new_title"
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

_acs_hud_wrap() {
  local txt="$1" max_w="$2"
  (( max_w < 16 )) && max_w=16
  local clean
  clean="$(printf '%s' "$txt" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r' | sed 's/\t/  /g')"
  if [[ -z "$clean" ]]; then
    printf '\n'
    return 0
  fi
  local para line word rem
  while IFS= read -r para || [[ -n "$para" ]]; do
    if (( ${#para} <= max_w )); then
      printf '%s\n' "$para"
      continue
    fi
    line=""
    for word in $para; do
      if (( ${#word} > max_w )); then
        if [[ -n "$line" ]]; then
          printf '%s\n' "$line"
          line=""
        fi
        rem="$word"
        while (( ${#rem} > max_w )); do
          printf '%s\n' "${rem:0:$max_w}"
          rem="${rem:$max_w}"
        done
        [[ -n "$rem" ]] && line="$rem"
        continue
      fi
      if [[ -z "$line" ]]; then
        line="$word"
      elif (( ${#line} + 1 + ${#word} <= max_w )); then
        line="${line} ${word}"
      else
        printf '%s\n' "$line"
        line="$word"
      fi
    done
    [[ -n "$line" ]] && printf '%s\n' "$line"
  done <<< "$clean"
}

acs_hud_summary() {
  local status="${1:-success}" title="${2:-}"
  shift 2 2>/dev/null || shift $# 2>/dev/null || true
  local use_ansi=0 use_utf8=0
  if [[ -z "${NO_COLOR:-}" && ( -t 1 || "${ACS_HUD_FORCE_ANSI:-}" == "1" ) ]]; then
    use_ansi=1
  fi
  if [[ "${ACS_HUD_ASCII:-0}" != "1" && "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" =~ [Uu][Tt][Ff]-?8 ]]; then
    use_utf8=1
  fi
  local term_w max_line_w box_w inner_w
  term_w="$(_acs_hud_width)"
  max_line_w=$((term_w - 1))
  (( max_line_w < 39 )) && max_line_w=39
  box_w=$((max_line_w - 4))
  (( box_w > 64 )) && box_w=64
  (( box_w < 20 )) && box_w=20
  inner_w=$((box_w - 2))

  local box_tl="+" box_tr="+" box_bl="+" box_br="+" box_h="-" box_v="|"
  if (( use_utf8 == 1 )); then
    box_tl="┌"; box_tr="┐"; box_bl="└"; box_br="┘"; box_h="─"; box_v="│"
  fi

  local tag color_code
  case "$status" in
    success)
      [[ -z "$title" ]] && title="SUCCESS"
      color_code="32"
      if (( use_ansi == 1 && use_utf8 == 1 )); then tag="✓"; else tag="[OK]"; fi
      ;;
    partial)
      [[ -z "$title" ]] && title="COMPLETE WITH WARNINGS"
      color_code="33"
      if (( use_ansi == 1 && use_utf8 == 1 )); then tag="▲"; else tag="[WARN]"; fi
      ;;
    *)
      [[ -z "$title" ]] && title="FAILED"
      color_code="31"
      if (( use_ansi == 1 && use_utf8 == 1 )); then tag="✗"; else tag="[FAIL]"; fi
      ;;
  esac

  local hdr=" ${tag} ${title} "
  hdr="$(_acs_hud_trunc "$hdr" "$inner_w")"
  local pad=$((box_w - ${#hdr} - 1))
  (( pad < 1 )) && pad=1

  printf '\n'
  if (( use_ansi == 1 )); then
    printf '  \033[%sm%s%s\033[1m%s\033[0m\033[%sm%s%s\033[0m\n' "$color_code" "$box_tl" "$box_h" "$hdr" "$color_code" "$(_acs_hud_repeat "$box_h" "$pad")" "$box_tr"
  else
    printf '  %s%s%s%s%s\n' "$box_tl" "$box_h" "$hdr" "$(_acs_hud_repeat "$box_h" "$pad")" "$box_tr"
  fi

  local arg row
  local wrote=0
  for arg in "$@"; do
    while IFS= read -r row; do
      wrote=1
      if (( use_ansi == 1 )); then
        printf '  \033[%sm%s\033[0m \033[1;37m%-*s\033[0m \033[%sm%s\033[0m\n' "$color_code" "$box_v" "$inner_w" "$row" "$color_code" "$box_v"
      else
        printf '  %s %-*s %s\n' "$box_v" "$inner_w" "$row" "$box_v"
      fi
    done < <(_acs_hud_wrap "$arg" "$inner_w")
  done
  if (( wrote == 0 )); then
    if (( use_ansi == 1 )); then
      printf '  \033[%sm%s\033[0m \033[1;37m%-*s\033[0m \033[%sm%s\033[0m\n' "$color_code" "$box_v" "$inner_w" "" "$color_code" "$box_v"
    else
      printf '  %s %-*s %s\n' "$box_v" "$inner_w" "" "$box_v"
    fi
  fi

  if (( use_ansi == 1 )); then
    printf '  \033[%sm%s%s%s\033[0m\n' "$color_code" "$box_bl" "$(_acs_hud_repeat "$box_h" "$box_w")" "$box_br"
  else
    printf '  %s%s%s\n' "$box_bl" "$(_acs_hud_repeat "$box_h" "$box_w")" "$box_br"
  fi
  printf '\n'
}

acs_cleanup_stale_cache() {
  local acs_home="${1:-}"
  local user_home="${2:-$HOME}"
  if [[ -z "$acs_home" && -n "$user_home" ]]; then
    acs_home="$user_home/.acs"
  fi
  local lic
  for lic in "$acs_home/license.json" "$acs_home/license/license.json"; do
    if [[ -n "$acs_home" && -f "$lic" ]]; then
      if [[ ! -s "$lic" ]]; then
        rm -f "$lic" || true
        acs_hud_log "Removed empty stale $(basename "$lic")"
      elif grep -qE '"valid"[[:space:]]*:[[:space:]]*false|"license_?type"[[:space:]]*:[[:space:]]*"unknown"' "$lic" 2>/dev/null; then
        rm -f "$lic" || true
        acs_hud_log "Removed stale invalid $(basename "$lic")"
      fi
    fi
  done
  if [[ -n "$acs_home" && -d "$acs_home/bin" ]]; then
    find "$acs_home/bin" -maxdepth 1 -name '*.part' -delete 2>/dev/null || true
  fi

  if [[ -n "$user_home" ]]; then
    local cfg bname tmp_file bom_hex
    for cfg in \
      "$user_home/.config/opencode/opencode.json" \
      "$user_home/.config/opencode/opencode.jsonc" \
      "$user_home/.acs/config.json" \
      "$user_home/.claude/settings.json"
    do
      if [[ -f "$cfg" && ! -L "$cfg" ]]; then
        bom_hex="$(od -An -tx1 -N3 "$cfg" 2>/dev/null | tr -d ' \t\r\n' || true)"
        if [[ "$bom_hex" == "efbbbf" ]]; then
          tmp_file="${cfg}.tmp.$$"
          if tail -c +4 "$cfg" > "$tmp_file" 2>/dev/null && cat "$tmp_file" > "$cfg" 2>/dev/null; then
            rm -f "$tmp_file" 2>/dev/null || true
            bname="$(basename "$cfg")"
            acs_hud_log "Stripped UTF-8 BOM from $bname"
          else
            rm -f "$tmp_file" 2>/dev/null || true
          fi
        fi
      fi
    done

    local hermes_parent="$user_home/.hermes"
    local hermes_agent="$hermes_parent/hermes-agent"
    if [[ -d "$hermes_parent" && ! -L "$hermes_parent" && -d "$hermes_agent" && ! -L "$hermes_agent" ]]; then
      if [[ ! -f "$hermes_agent/pyproject.toml" && ! -f "$hermes_agent/setup.py" ]]; then
        if rm -rf "$hermes_agent" 2>/dev/null; then
          acs_hud_log "Removed incomplete hermes-agent directory"
        fi
      fi
    fi
  fi
}
