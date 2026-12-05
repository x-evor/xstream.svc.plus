#!/usr/bin/env bash
# Ensures Xcode Flutter assemble/backend builds always carry BUILD_ID (7-char git
# short commit), BUILD_DATE, and BRANCH_NAME in DART_DEFINES without clobbering
# existing Flutter-generated defines.

_xconnect_inject_dart_defines() {
  local repo_root
  repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

  local resolved_build_id=""
  local candidate="${BUILD_ID:-}"
  if [[ "$candidate" =~ ^[0-9a-fA-F]{7,40}$ && ! "$candidate" =~ ^0+$ ]]; then
    resolved_build_id="$(printf '%s' "${candidate:0:7}" | tr '[:upper:]' '[:lower:]')"
  else
    resolved_build_id="$(git -C "$repo_root" rev-parse --short=7 HEAD 2>/dev/null || true)"
  fi

  local resolved_build_date="${BUILD_DATE:-$(date '+%Y-%m-%d')}"
  local resolved_branch="${BRANCH:-${BRANCH_NAME:-$(git -C "$repo_root" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)}}"
  local resolved_account_deletion="${XCONNECT_ACCOUNT_DELETION_ENABLED:-true}"
  local has_account_deletion=0

  local -a entries=()
  if [[ -n "${DART_DEFINES:-}" ]]; then
    local -a raw_tokens=()
    local old_ifs="$IFS"
    IFS=','
    read -ra raw_tokens <<< "$DART_DEFINES"
    IFS="$old_ifs"

    local token decoded
    for token in "${raw_tokens[@]}"; do
      [[ -z "$token" ]] && continue
      decoded="$(printf '%s' "$token" | base64 --decode 2>/dev/null || printf '%s' "$token" | base64 -D 2>/dev/null || true)"
      if [[ -n "$resolved_build_id" ]]; then
        case "$decoded" in
          BUILD_ID=*|BUILD_DATE=*|BRANCH_NAME=*)
            continue
            ;;
        esac
      fi
      case "$decoded" in
        XCONNECT_ACCOUNT_DELETION_ENABLED=*)
          has_account_deletion=1
          ;;
      esac
      entries+=("$token")
    done
  fi

  if [[ -n "$resolved_build_id" ]]; then
    local kv encoded
    for kv in \
      "BRANCH_NAME=${resolved_branch}" \
      "BUILD_ID=${resolved_build_id}" \
      "BUILD_DATE=${resolved_build_date}"; do
      encoded="$(printf '%s' "$kv" | base64 | tr -d '\r\n')"
      entries+=("$encoded")
    done
  fi

  if [[ "$has_account_deletion" -eq 0 ]]; then
    entries+=("$(printf '%s' "XCONNECT_ACCOUNT_DELETION_ENABLED=${resolved_account_deletion}" | base64 | tr -d '\r\n')")
  fi

  local joined=""
  local item
  for item in "${entries[@]}"; do
    if [[ -z "$joined" ]]; then
      joined="$item"
    else
      joined="${joined},${item}"
    fi
  done
  export DART_DEFINES="$joined"
}

_xconnect_inject_dart_defines
unset -f _xconnect_inject_dart_defines
