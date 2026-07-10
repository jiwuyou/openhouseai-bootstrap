#!/usr/bin/env bash
set -euo pipefail

mode="${1:-status}"

is_termux() {
  [ -n "${PREFIX:-}" ] && [ -d "${PREFIX:-}/bin" ] && [ -d "/data/data/com.termux/files" ]
}

is_current_ubuntu() {
  [ -f /etc/os-release ] && grep -qi '^ID=ubuntu' /etc/os-release
}

detect_runtime() {
  if is_current_ubuntu; then
    printf 'ubuntu'
  elif is_termux; then
    printf 'termux'
  else
    printf 'unknown'
  fi
}

json_escape() {
  printf '%s' "$1" | sed \
    -e ':a;N;$!ba' \
    -e 's/\\/\\\\/g' \
    -e 's/"/\\"/g' \
    -e 's/\n/\\n/g' \
    -e 's/\r/\\r/g' \
    -e 's/\t/\\t/g'
}

json_string() {
  printf '"%s"' "$(json_escape "$1")"
}

json_nullable_string() {
  if [ -n "${1:-}" ]; then
    json_string "$1"
  else
    printf 'null'
  fi
}

bool() {
  if [ "$1" = "1" ]; then
    printf 'true'
  else
    printf 'false'
  fi
}

is_truthy() {
  case "${1:-}" in
    1|true|TRUE|True|yes|YES|Yes|on|ON|On)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

have() {
  command -v "$1" >/dev/null 2>&1
}

now_epoch() {
  date +%s 2>/dev/null || printf '0'
}

now_iso() {
  date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || printf ''
}

epoch_to_iso() {
  local epoch="${1:-}"
  case "$epoch" in
    ""|*[!0-9]*)
      printf ''
      return
      ;;
  esac
  date -u -d "@$epoch" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null \
    || date -u -r "$epoch" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null \
    || printf ''
}

clean_state_value() {
  printf '%s' "${1:-}" | tr '\r\n' '  ' | sed 's/[[:cntrl:]]//g'
}

default_health_state_dir() {
  if [ -n "${SMALLPHONEAI_HEALTH_STATE_DIR:-}" ]; then
    printf '%s\n' "$SMALLPHONEAI_HEALTH_STATE_DIR"
  elif [ -n "${SMALLPHONEAI_ROOT:-}" ]; then
    printf '%s/state\n' "$SMALLPHONEAI_ROOT"
  elif [ -n "${SMALLPHONEAI_TERMUX_HOME:-}" ]; then
    printf '%s/.smallphoneai-bootstrap/state\n' "$SMALLPHONEAI_TERMUX_HOME"
  else
    printf '%s/.smallphoneai-bootstrap/state\n' "${HOME:-/tmp}"
  fi
}

state_get() {
  local key="$1"
  local fallback="${2:-}"
  if [ -f "$health_state_file" ]; then
    sed -n "s/^$key=//p" "$health_state_file" | tail -n 1
  else
    printf '%s\n' "$fallback"
  fi
}

normalize_health_interval_days() {
  local value="${1:-}"
  case "$value" in
    ""|*[!0-9]*)
      printf '7'
      ;;
    0)
      printf '7'
      ;;
    *)
      printf '%s' "$value"
      ;;
  esac
}

load_health_state() {
  health_first_signed_at="$(state_get FIRST_BOOTSTRAP_AI_SIGNED_AT "")"
  health_first_signer="$(state_get FIRST_BOOTSTRAP_AI_SIGNER "")"
  health_second_signed_at="$(state_get SECOND_BOOTSTRAP_AI_SIGNED_AT "")"
  health_second_signer="$(state_get SECOND_BOOTSTRAP_AI_SIGNER "")"
  health_last_full_at="$(state_get LAST_FULL_HEALTH_CHECK_AT "")"
  health_last_full_epoch="$(state_get LAST_FULL_HEALTH_CHECK_EPOCH "")"
  health_interval_days="$(normalize_health_interval_days "${OPENHOUSE_FULL_HEALTH_CHECK_INTERVAL_DAYS:-${SMALLPHONEAI_FULL_HEALTH_CHECK_INTERVAL_DAYS:-$(state_get FULL_HEALTH_CHECK_INTERVAL_DAYS 7)}}")"
}

health_signature_dir() {
  local candidate
  for candidate in \
    "${OPENHOUSE_HEALTH_SIGNATURE_DIR:-}" \
    "${SMALLPHONEAI_HEALTH_SIGNATURE_DIR:-}"; do
    [ -n "$candidate" ] && { printf '%s\n' "$candidate"; return 0; }
  done
  for candidate in \
    "${HOME:+$HOME/.openhouseai/health-signatures}" \
    "${HOME:+$HOME/.smallphoneai/health-signatures}" \
    "${SMALLPHONEAI_TERMUX_HOME:+$SMALLPHONEAI_TERMUX_HOME/.openhouseai/health-signatures}" \
    "${SMALLPHONEAI_TERMUX_HOME:+$SMALLPHONEAI_TERMUX_HOME/.smallphoneai/health-signatures}"; do
    [ -n "$candidate" ] && { printf '%s\n' "$candidate"; return 0; }
  done
  printf '%s\n' "${HOME:-/root}/.openhouseai/health-signatures"
}

find_health_signature_file() {
  local stage="$1"
  local dir candidate
  dir="$(health_signature_dir)"
  case "$stage" in
    1|stage1|bootstrap-stage-1)
      for candidate in \
        "$dir/bootstrap-stage-1.json" \
        "$dir/stage1-bootstrap-ai.json" \
        "$dir/phase1-bootstrap-ai.json" \
        "$dir/first-stage-bootstrap-ai.json" \
        "$dir/stage-one-bootstrap-ai.json"; do
        [ -f "$candidate" ] && { printf '%s\n' "$candidate"; return 0; }
      done
      ;;
    2|stage2|bootstrap-stage-2)
      for candidate in \
        "$dir/bootstrap-stage-2.json" \
        "$dir/stage2-bootstrap-ai.json" \
        "$dir/phase2-bootstrap-ai.json" \
        "$dir/second-stage-bootstrap-ai.json" \
        "$dir/stage-two-bootstrap-ai.json"; do
        [ -f "$candidate" ] && { printf '%s\n' "$candidate"; return 0; }
      done
      ;;
  esac
  return 1
}

read_json_key() {
  local file="$1"
  local key="$2"
  [ -f "$file" ] || return 1
  sed -n "s/.*\"$key\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$file" | head -n 1
}

read_signature_signer() {
  local file="$1"
  local key value
  for key in agent signerId signedBy signer ai model; do
    value="$(read_json_key "$file" "$key" || true)"
    if [ -n "$value" ]; then
      printf '%s\n' "$value"
      return 0
    fi
  done
  return 1
}

read_signature_signed_at() {
  local file="$1"
  local key value
  for key in signedAt completedAt checkedAt timestamp; do
    value="$(read_json_key "$file" "$key" || true)"
    if [ -n "$value" ]; then
      printf '%s\n' "$value"
      return 0
    fi
  done
  return 1
}

load_json_health_signatures() {
  local file signer signed_at
  file="$(find_health_signature_file 1 || true)"
  if [ -n "$file" ]; then
    signer="$(read_signature_signer "$file" || true)"
    signed_at="$(read_signature_signed_at "$file" || true)"
    if [ -n "$signer" ]; then
      health_first_signer="$signer"
      health_first_signed_at="${signed_at:-$health_first_signed_at}"
    fi
  fi
  file="$(find_health_signature_file 2 || true)"
  if [ -n "$file" ]; then
    signer="$(read_signature_signer "$file" || true)"
    signed_at="$(read_signature_signed_at "$file" || true)"
    if [ -n "$signer" ]; then
      health_second_signer="$signer"
      health_second_signed_at="${signed_at:-$health_second_signed_at}"
    fi
  fi
}

write_health_state() {
  local tmp
  mkdir -p "$(dirname "$health_state_file")"
  tmp="$health_state_file.$$"
  {
    printf 'HEALTH_STATE_VERSION=1\n'
    printf 'FIRST_BOOTSTRAP_AI_SIGNED_AT=%s\n' "$(clean_state_value "$health_first_signed_at")"
    printf 'FIRST_BOOTSTRAP_AI_SIGNER=%s\n' "$(clean_state_value "$health_first_signer")"
    printf 'SECOND_BOOTSTRAP_AI_SIGNED_AT=%s\n' "$(clean_state_value "$health_second_signed_at")"
    printf 'SECOND_BOOTSTRAP_AI_SIGNER=%s\n' "$(clean_state_value "$health_second_signer")"
    printf 'LAST_FULL_HEALTH_CHECK_AT=%s\n' "$(clean_state_value "$health_last_full_at")"
    printf 'LAST_FULL_HEALTH_CHECK_EPOCH=%s\n' "$(clean_state_value "$health_last_full_epoch")"
    printf 'FULL_HEALTH_CHECK_INTERVAL_DAYS=%s\n' "$(clean_state_value "$health_interval_days")"
  } > "$tmp"
  chmod 600 "$tmp" 2>/dev/null || true
  mv "$tmp" "$health_state_file"
}

write_health_signature_json() {
  local slot="$1"
  local signer="$2"
  local signed_at="$3"
  local dir file stage_label tmp
  dir="$(health_signature_dir)"
  mkdir -p "$dir"
  case "$slot" in
    first_bootstrap_ai)
      file="$dir/bootstrap-stage-1.json"
      stage_label="bootstrap-stage-1"
      ;;
    second_bootstrap_ai)
      file="$dir/bootstrap-stage-2.json"
      stage_label="bootstrap-stage-2"
      ;;
    *)
      return 0
      ;;
  esac
  tmp="$file.$$"
  {
    printf '{"schema":1,"slot":'
    json_string "$slot"
    printf ',"stage":'
    json_string "$stage_label"
    printf ',"agent":'
    json_string "$signer"
    printf ',"signer":'
    json_string "$signer"
    printf ',"signedAt":'
    json_string "$signed_at"
    printf '}\n'
  } > "$tmp"
  chmod 600 "$tmp" 2>/dev/null || true
  mv "$tmp" "$file"
}

record_bootstrap_ai_signature() {
  local slot="$1"
  local signer="${2:-${SMALLPHONEAI_BOOTSTRAP_AI_SIGNER:-}}"
  local signed_at

  if [ -z "$signer" ]; then
    printf 'missing signer for %s\n' "$slot" >&2
    exit 2
  fi

  signed_at="$(now_iso)"

  case "$slot" in
    first_bootstrap_ai)
      health_first_signed_at="$signed_at"
      health_first_signer="$signer"
      ;;
    second_bootstrap_ai)
      health_second_signed_at="$signed_at"
      health_second_signer="$signer"
      ;;
    *)
      printf 'unknown bootstrap ai signature slot: %s\n' "$slot" >&2
      exit 2
      ;;
  esac
  write_health_signature_json "$slot" "$signer" "$signed_at"
  write_health_state
}

record_full_health_check() {
  health_last_full_epoch="$(now_epoch)"
  health_last_full_at="$(epoch_to_iso "$health_last_full_epoch")"
  if [ -z "$health_last_full_at" ]; then
    health_last_full_at="$(now_iso)"
  fi
  write_full_health_check_json
  write_health_state
}

write_full_health_check_json() {
  local file tmp
  file="${OPENHOUSE_FULL_HEALTH_CHECK_LAST_FILE:-${SMALLPHONEAI_FULL_HEALTH_CHECK_LAST_FILE:-${HOME:-/root}/.openhouseai/health-checks/last-full-check.json}}"
  mkdir -p "$(dirname "$file")"
  tmp="$file.$$"
  {
    printf '{"schema":1,"completedAt":'
    json_string "$health_last_full_at"
    printf ',"epochSeconds":%s,"source":"bootstrap-health-check"}\n' "$health_last_full_epoch"
  } > "$tmp"
  chmod 600 "$tmp" 2>/dev/null || true
  mv "$tmp" "$file"
}

set_full_health_check_interval() {
  local value="${1:-}"
  case "$value" in
    ""|*[!0-9]*|0)
      printf 'invalid full health check interval days: %s\n' "$value" >&2
      exit 2
      ;;
  esac
  health_interval_days="$value"
  write_health_state
}

calculate_health_check_state() {
  local current interval_seconds next_epoch

  current="$(now_epoch)"
  interval_seconds=$((health_interval_days * 86400))
  full_health_check_due=1
  next_full_health_check_at=""
  if [ -n "$health_last_full_epoch" ]; then
    case "$health_last_full_epoch" in
      *[!0-9]*)
        full_health_check_due=1
        ;;
      *)
        next_epoch=$((health_last_full_epoch + interval_seconds))
        next_full_health_check_at="$(epoch_to_iso "$next_epoch")"
        if [ "$current" -lt "$next_epoch" ]; then
          full_health_check_due=0
        fi
        ;;
    esac
  fi

  first_bootstrap_ai_signed=0
  second_bootstrap_ai_signed=0
  [ -n "$health_first_signed_at" ] && [ -n "$health_first_signer" ] && first_bootstrap_ai_signed=1
  [ -n "$health_second_signed_at" ] && [ -n "$health_second_signer" ] && second_bootstrap_ai_signed=1

  bootstrap_ai_signature_signed_count=$((first_bootstrap_ai_signed + second_bootstrap_ai_signed))
  bootstrap_ai_signature_complete=0
  bootstrap_ai_signature_status="missing"

  if [ "$first_bootstrap_ai_signed" = "1" ] && [ "$second_bootstrap_ai_signed" = "0" ]; then
    bootstrap_ai_signature_status="needs_second_bootstrap_ai_signature"
  elif [ "$first_bootstrap_ai_signed" = "0" ] && [ "$second_bootstrap_ai_signed" = "1" ]; then
    bootstrap_ai_signature_status="needs_first_bootstrap_ai_signature"
  elif [ "$first_bootstrap_ai_signed" = "1" ] && [ "$second_bootstrap_ai_signed" = "1" ]; then
    if [ -n "$health_first_signer" ] && [ "$health_first_signer" = "$health_second_signer" ]; then
      bootstrap_ai_signature_status="needs_distinct_bootstrap_ai_signers"
    else
      bootstrap_ai_signature_status="complete"
      bootstrap_ai_signature_complete=1
    fi
  fi
}

signature_slot_object() {
  local slot="$1"
  local signed_at="$2"
  local signer="$3"
  local signed=0
  [ -n "$signed_at" ] && [ -n "$signer" ] && signed=1

  printf '{"slot":'
  json_string "$slot"
  printf ',"agent":'
  json_nullable_string "$signer"
  printf ',"signed":%s,"signedAt":' "$(bool "$signed")"
  json_nullable_string "$signed_at"
  printf ',"signer":'
  json_nullable_string "$signer"
  printf '}'
}

health_signoff_docs_array() {
  printf '['
  json_string "/root/openhouse/docs/OPENHOUSE_HEALTH_SIGNOFF.md"
  printf ','
  json_string "/root/openhouse/docs/openhouse-install-flow.md"
  printf ','
  json_string "/root/openhouse/docs/service-manager.md"
  printf ','
  json_string "/root/openhouse/docs/OPENHOUSE_FIRST_CONFIGURATION.md"
  printf ','
  json_string "/root/openhouseai-docs/official/OPENHOUSE_HEALTH_SIGNOFF.md"
  printf ']'
}

second_bootstrap_ai_copy_prompt() {
  cat <<'EOF'
你是 OpenHouseAI / SmallPhoneAI 的二阶段引导 AI。请在用户设备上独立完成二阶段健康检查签名。

必须先阅读这些文档，按存在的路径优先：
- /root/openhouse/docs/OPENHOUSE_HEALTH_SIGNOFF.md
- /root/openhouse/docs/openhouse-install-flow.md
- /root/openhouse/docs/service-manager.md
- /root/openhouse/docs/OPENHOUSE_FIRST_CONFIGURATION.md
- 如果 /root/openhouse/docs 不存在，使用 /root/openhouseai-docs/official 下的同名文档。

任务：
1. 在 bootstrap.sh 所在目录运行 `bash bootstrap.sh status`，读取健康检查 JSON，重点查看 `healthCheck`、`healthSignatures` 或 `bootstrapAiSignatures`、运行栈 readiness、fullHealthCheckDue。
2. 确认一阶段引导 AI 已签名，但二阶段签名缺失或不合格；不要把一阶段签名当作完整通过。
3. 参考文档独立复核 service-manager、pi-agent/pi-web 或 SmallPhone 兼容服务、OpenHouseAI/AionUI(smallhouseai)、cc/codex/Claude Code/Codex 或其它可用 AI 工作台。
4. 签名只需要明文 agent 名，例如 pi、claude-code、codex、openhouseai、hermes 或其它第二个 AI 的稳定名称。
5. 不要在回复、日志或签名记录中写入 API key、token、Authorization、cookie 或其它密钥。
6. 如果复核通过，在 bootstrap.sh 所在目录执行，例如：
   `bash bootstrap.sh sign-second-bootstrap-ai codex`
   或 `bash bootstrap.sh sign-second-bootstrap-ai claude-code`
   或 `bash bootstrap.sh sign-second-bootstrap-ai openhouseai`
7. 再次运行 `bash bootstrap.sh status`，确认完整签名状态为 true；如果仍未通过，向用户报告缺项和下一步。
EOF
}

bootstrap_ai_signature_message() {
  case "$bootstrap_ai_signature_status" in
    complete)
      printf '一阶段和二阶段引导 AI 均已完成健康检查签名。'
      ;;
    needs_second_bootstrap_ai_signature)
      printf '一阶段引导 AI 已签名，但二阶段引导 AI 还没有完成签名；请让一阶段 AI 帮助你启用一个可用的第二个 AI，再把可复制提示词交给第二个 AI。'
      ;;
    needs_first_bootstrap_ai_signature)
      printf '二阶段引导 AI 已签名，但缺少一阶段引导 AI 签名；签名状态在补齐前不会标为通过。'
      ;;
    needs_distinct_bootstrap_ai_signers)
      printf '一阶段和二阶段引导签名必须由不同 AI 完成；请找第二个 AI 重新完成二阶段引导签名。'
      ;;
    *)
      printf '尚未完成引导阶段健康检查签名；完整健康检查需要两个不同 AI 分别签名。'
      ;;
  esac
}

prompt_object() {
  local code="$1"
  local message="$2"
  local copy_prompt="${3:-}"
  printf '{"code":'
  json_string "$code"
  printf ',"message":'
  json_string "$message"
  if [ -n "$copy_prompt" ]; then
    printf ',"copyPrompt":'
    json_string "$copy_prompt"
    printf ',"documents":'
    health_signoff_docs_array
  fi
  printf '}'
}

bootstrap_ai_signature_feedback_object() {
  local copy_prompt=""
  case "$bootstrap_ai_signature_status" in
    needs_second_bootstrap_ai_signature|needs_distinct_bootstrap_ai_signers)
      copy_prompt="$(second_bootstrap_ai_copy_prompt)"
      ;;
  esac

  printf '{"code":'
  json_string "$bootstrap_ai_signature_status"
  printf ',"message":'
  json_string "$(bootstrap_ai_signature_message)"
  printf ',"copyPrompt":'
  if [ -n "$copy_prompt" ]; then
    json_string "$copy_prompt"
  else
    printf 'null'
  fi
  printf ',"documents":'
  health_signoff_docs_array
  printf '}'
}

health_prompts_array() {
  local sep=""
  printf '['
  if [ "$full_health_check_due" = "1" ]; then
    printf '%s' "$sep"
    prompt_object "full_health_check_due" "已到全面健康检查提醒时间，请运行完整检查并在完成后记录 last_full_health_check_at。"
    sep=","
  fi
  case "$bootstrap_ai_signature_status" in
    needs_second_bootstrap_ai_signature)
      printf '%s' "$sep"
      prompt_object "needs_second_bootstrap_ai_signature" "$(bootstrap_ai_signature_message)" "$(second_bootstrap_ai_copy_prompt)"
      ;;
    needs_first_bootstrap_ai_signature)
      printf '%s' "$sep"
      prompt_object "needs_first_bootstrap_ai_signature" "第二阶段引导 AI 已签名，但缺少第一阶段引导 AI 签名；签名状态在补齐前不会标为通过。"
      ;;
    needs_distinct_bootstrap_ai_signers)
      printf '%s' "$sep"
      prompt_object "needs_distinct_bootstrap_ai_signers" "$(bootstrap_ai_signature_message)" "$(second_bootstrap_ai_copy_prompt)"
      ;;
  esac
  printf ']'
}

bootstrap_ai_signatures_object() {
  printf '{"complete":%s,"status":' "$(bool "$bootstrap_ai_signature_complete")"
  json_string "$bootstrap_ai_signature_status"
  printf ',"signedCount":%s,"requiredCount":2,"requiresDifferentAi":true' "$bootstrap_ai_signature_signed_count"
  printf ',"requiredSlots":["first_bootstrap_ai","second_bootstrap_ai"]'
  printf ',"needsSecondBootstrapAiSignature":%s' "$(bool "$([ "$bootstrap_ai_signature_status" = "needs_second_bootstrap_ai_signature" ] && printf 1 || printf 0)")"
  printf ',"feedback":'
  bootstrap_ai_signature_feedback_object
  printf ',"slots":{"first_bootstrap_ai":'
  signature_slot_object "first_bootstrap_ai" "$health_first_signed_at" "$health_first_signer"
  printf ',"second_bootstrap_ai":'
  signature_slot_object "second_bootstrap_ai" "$health_second_signed_at" "$health_second_signer"
  printf '}}'
}

source_health_signatures_object() {
  printf '{"schema":1,"scope":"bootstrap-guidance","complete":%s,"status":' "$(bool "$bootstrap_ai_signature_complete")"
  json_string "$bootstrap_ai_signature_status"
  printf ',"message":'
  json_string "$(bootstrap_ai_signature_message)"
  printf ',"feedback":'
  bootstrap_ai_signature_feedback_object
  printf ',"directory":'
  json_string "$(health_signature_dir)"
  printf ',"policy":{"requiredSlots":["first_bootstrap_ai","second_bootstrap_ai"],"requiredStages":["bootstrap-stage-1","bootstrap-stage-2"],"requiresDistinctAi":true,"stage1Label":"一阶段引导 AI 签名","stage2Label":"二阶段引导 AI 签名","partialStage1BlocksCompletePass":true},"stages":['
  signature_slot_object "first_bootstrap_ai" "$health_first_signed_at" "$health_first_signer"
  printf ','
  signature_slot_object "second_bootstrap_ai" "$health_second_signed_at" "$health_second_signer"
  printf ']}'
}

source_full_health_check_object() {
  printf '{"schema":1,"due":%s,"full_health_check_due":%s,"intervalDays":%s,"full_health_check_interval_days":%s,"lastCompletedAt":' "$(bool "$full_health_check_due")" "$(bool "$full_health_check_due")" "$health_interval_days" "$health_interval_days"
  json_nullable_string "$health_last_full_at"
  printf ',"last_full_health_check_at":'
  json_nullable_string "$health_last_full_at"
  printf ',"lastCompletedEpoch":'
  if [ -n "$health_last_full_epoch" ] && [ "${health_last_full_epoch//[0-9]/}" = "" ]; then
    printf '%s' "$health_last_full_epoch"
  else
    printf 'null'
  fi
  printf ',"message":'
  if [ "$full_health_check_due" = "1" ]; then
    json_string "已到全面健康检查提醒时间，请运行 bash bootstrap.sh check。"
  else
    json_string "全面健康检查仍在提醒周期内。"
  fi
  printf '}'
}

health_check_object() {
  printf '{"stateFile":'
  json_string "$health_state_file"
  printf ',"lastFullHealthCheckAt":'
  json_nullable_string "$health_last_full_at"
  printf ',"lastFullHealthCheckEpoch":'
  if [ -n "$health_last_full_epoch" ] && [ "${health_last_full_epoch//[0-9]/}" = "" ]; then
    printf '%s' "$health_last_full_epoch"
  else
    printf 'null'
  fi
  printf ',"fullHealthCheckIntervalDays":%s' "$health_interval_days"
  printf ',"fullHealthCheckDue":%s,"full_health_check_due":%s' "$(bool "$full_health_check_due")" "$(bool "$full_health_check_due")"
  printf ',"nextFullHealthCheckAt":'
  json_nullable_string "$next_full_health_check_at"
  printf ',"bootstrapAiSignatures":'
  bootstrap_ai_signatures_object
  printf ',"prompts":'
  health_prompts_array
  printf '}'
}

probe_url() {
  local url="$1"
  if have curl && curl -fsS --max-time 2 "$url" >/dev/null 2>&1; then
    printf '1'
  else
    printf '0'
  fi
}

probe_tcp() {
  local host="${1:-}"
  local port="${2:-}"
  case "$host" in
    ""|*[!A-Za-z0-9_.-]*)
      printf '0'
      return
      ;;
  esac
  case "$port" in
    ""|*[!0-9]*)
      printf '0'
      return
      ;;
  esac
  if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ] || ! command -v timeout >/dev/null 2>&1; then
    printf '0'
    return
  fi
  if timeout 2 bash -c ': >/dev/tcp/$1/$2' _ "$host" "$port" >/dev/null 2>&1; then
    printf '1'
  else
    printf '0'
  fi
}

if [ "$mode" = "hooks" ]; then
  cat <<'EOF'
{"schema":1,"product":"SmallPhoneAI","hooks":[{"id":"install","command":["bash","bootstrap.sh","install"],"idempotent":true,"reportsFinalHealth":true,"finalHealth":{"format":"json","source":"final stdout object"}},{"id":"full","command":["bash","bootstrap.sh","full"],"idempotent":true,"reportsFinalHealth":true,"finalHealth":{"format":"json","source":"final stdout object"}},{"id":"check","command":["bash","bootstrap.sh","check"],"output":"json","idempotent":true},{"id":"status","command":["bash","bootstrap.sh","status"],"output":"json","idempotent":true},{"id":"hooks","command":["bash","bootstrap.sh","hooks"],"output":"json","idempotent":true},{"id":"start","command":["bash","bootstrap.sh","start"],"idempotent":true,"reportsFinalHealth":true,"finalHealth":{"format":"json","source":"final stdout object"}},{"id":"repair","command":["bash","bootstrap.sh","repair"],"idempotent":true,"reportsFinalHealth":true,"finalHealth":{"format":"json","source":"final stdout object"}},{"id":"components","command":["bash","bootstrap.sh","components"],"idempotent":true},{"id":"sync-core-stack","command":["bash","bootstrap.sh","sync-core-stack"],"idempotent":true,"reportsFinalHealth":true,"finalHealth":{"format":"json","source":"final stdout object"}},{"id":"post-apk-update","command":["bash","bootstrap.sh","post-apk-update"],"idempotent":true,"reportsFinalHealth":true,"finalHealth":{"format":"json","source":"final stdout object"}}]}
EOF
  exit 0
fi

if is_termux && [ "${SMALLPHONEAI_STATUS_IN_UBUNTU:-0}" = "1" ]; then
  if command -v proot-distro >/dev/null 2>&1 && proot-distro login ubuntu -- true >/dev/null 2>&1; then
    SMALLPHONEAI_STATUS_IN_UBUNTU=0 \
      proot-distro login ubuntu -- env \
        SMALLPHONEAI_COMPONENT_REPO_ROOT="${SMALLPHONEAI_COMPONENT_REPO_ROOT:-/root/smallphoneai-repos}" \
        SMALLPHONEAI_ALLOW_DEV_COMPONENT_PATHS="${SMALLPHONEAI_ALLOW_DEV_COMPONENT_PATHS:-}" \
        SMALLPHONEAI_SERVICE_MANAGER_DIR="${SMALLPHONEAI_SERVICE_MANAGER_DIR:-}" \
        SMALLPHONEAI_CC_CONNECT_DIR="${SMALLPHONEAI_CC_CONNECT_DIR:-}" \
        SMALLPHONEAI_CC_CONNECT_DISABLED="${SMALLPHONEAI_CC_CONNECT_DISABLED:-}" \
        SMALLPHONEAI_DISABLE_CC_CONNECT="${SMALLPHONEAI_DISABLE_CC_CONNECT:-}" \
        SMALLPHONEAI_CC_CONNECT_HOST="${SMALLPHONEAI_CC_CONNECT_HOST:-}" \
        SMALLPHONEAI_CC_CONNECT_BRIDGE_PORT="${SMALLPHONEAI_CC_CONNECT_BRIDGE_PORT:-}" \
        SMALLPHONEAI_CC_CONNECT_MANAGEMENT_PORT="${SMALLPHONEAI_CC_CONNECT_MANAGEMENT_PORT:-}" \
        SMALLPHONEAI_SMALLPHONE_DIR="${SMALLPHONEAI_SMALLPHONE_DIR:-}" \
        SMALLPHONEAI_ROOT="${SMALLPHONEAI_ROOT:-}" \
        SMALLPHONEAI_TERMUX_HOME="${SMALLPHONEAI_TERMUX_HOME:-$HOME}" \
        OPENHOUSE_HEALTH_SIGNATURE_DIR="${OPENHOUSE_HEALTH_SIGNATURE_DIR:-}" \
        SMALLPHONEAI_HEALTH_SIGNATURE_DIR="${SMALLPHONEAI_HEALTH_SIGNATURE_DIR:-}" \
        SMALLPHONEAI_HEALTH_STATE_DIR="${SMALLPHONEAI_HEALTH_STATE_DIR:-}" \
        SMALLPHONEAI_HEALTH_STATE_FILE="${SMALLPHONEAI_HEALTH_STATE_FILE:-}" \
        OPENHOUSE_FULL_HEALTH_CHECK_INTERVAL_DAYS="${OPENHOUSE_FULL_HEALTH_CHECK_INTERVAL_DAYS:-}" \
        SMALLPHONEAI_FULL_HEALTH_CHECK_INTERVAL_DAYS="${SMALLPHONEAI_FULL_HEALTH_CHECK_INTERVAL_DAYS:-}" \
        OPENHOUSE_FULL_HEALTH_CHECK_LAST_FILE="${OPENHOUSE_FULL_HEALTH_CHECK_LAST_FILE:-}" \
        SMALLPHONEAI_FULL_HEALTH_CHECK_LAST_FILE="${SMALLPHONEAI_FULL_HEALTH_CHECK_LAST_FILE:-}" \
        SMALLPHONEAI_BOOTSTRAP_AI_SIGNER="${SMALLPHONEAI_BOOTSTRAP_AI_SIGNER:-}" \
        SERVICE_MANAGER_URL="${SERVICE_MANAGER_URL:-}" \
        bash -s "$@" < "$0"
    exit $?
  fi
fi

health_state_dir="$(default_health_state_dir)"
health_state_file="${SMALLPHONEAI_HEALTH_STATE_FILE:-$health_state_dir/health-check.env}"
load_health_state
load_json_health_signatures

case "$mode" in
  status|"")
    ;;
  check)
    record_full_health_check
    ;;
  record-full-health-check|mark-full-health-check|full-health-check-complete)
    record_full_health_check
    mode="status"
    ;;
  set-full-health-check-interval|configure-full-health-check-interval)
    set_full_health_check_interval "${2:-}"
    mode="status"
    ;;
  sign-first-bootstrap-ai|sign-first-bootstrap|first-bootstrap-ai-sign)
    record_bootstrap_ai_signature "first_bootstrap_ai" "${2:-}" "${3:-}" "${4:-}"
    mode="status"
    ;;
  sign-second-bootstrap-ai|sign-second-bootstrap|second-bootstrap-ai-sign)
    record_bootstrap_ai_signature "second_bootstrap_ai" "${2:-}" "${3:-}" "${4:-}"
    mode="status"
    ;;
  *)
    printf 'unknown health status mode: %s\n' "$mode" >&2
    exit 2
    ;;
esac

calculate_health_check_state

if is_termux; then
  repo_root="${SMALLPHONEAI_COMPONENT_REPO_ROOT:-$HOME/smallphoneai-repos}"
else
  repo_root="${SMALLPHONEAI_COMPONENT_REPO_ROOT:-/root/smallphoneai-repos}"
fi
allow_dev_component_paths() {
  case "${SMALLPHONEAI_ALLOW_DEV_COMPONENT_PATHS:-0}" in
    1|true|TRUE|True|yes|YES|Yes|on|ON|On)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

normalize_component_path() {
  local path="${1:-}"
  while [ "${path%/}" != "$path" ] && [ "$path" != "/" ]; do
    path="${path%/}"
  done
  printf '%s\n' "$path"
}

is_known_dev_component_path() {
  local path
  path="$(normalize_component_path "$1")"
  case "$path" in
    /root/projects/service-manager|/root/openhouse-connect-fresh|/root/cc-connect-fresh|/root/projects/smallphone/smallphone-active)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

default_path() {
  local repo_name="$1"
  shift
  local product_path="$repo_root/$repo_name"
  if allow_dev_component_paths; then
    local dev_path
    for dev_path in "$@"; do
      if [ -d "$dev_path" ]; then
        printf '%s\n' "$dev_path"
        return
      fi
    done
  fi
  printf '%s\n' "$product_path"
}

component_dir_from_env() {
  local env_value="$1"
  local repo_name="$2"
  shift 2
  local product_path="$repo_root/$repo_name"
  if [ -n "$env_value" ]; then
    if is_known_dev_component_path "$env_value" && ! allow_dev_component_paths; then
      printf '%s\n' "$product_path"
    else
      printf '%s\n' "$env_value"
    fi
    return
  fi
  default_path "$repo_name" "$@"
}

component_object() {
  local id="$1"
  local label="$2"
  local dir="$3"
  local enabled="${4:-1}"
  local present=0 install=0 check=0 register=0
  [ -d "$dir" ] && present=1
  [ -f "$dir/scripts/install.sh" ] && install=1
  [ -f "$dir/scripts/check.sh" ] && check=1
  [ -f "$dir/scripts/register-service.sh" ] && register=1
  printf '{"id":'
  json_string "$id"
  printf ',"label":'
  json_string "$label"
  printf ',"path":'
  json_string "$dir"
  printf ',"enabled":%s,"repoPresent":%s,"installScript":%s,"checkScript":%s,"registerServiceScript":%s}' \
    "$(bool "$enabled")" \
    "$(bool "$present")" "$(bool "$install")" "$(bool "$check")" "$(bool "$register")"
}

port_object() {
  local id="$1"
  local url="$2"
  local reachable="$3"
  local enabled="${4:-1}"
  printf '{"id":'
  json_string "$id"
  printf ',"url":'
  json_string "$url"
  printf ',"enabled":%s,"reachable":%s}' "$(bool "$enabled")" "$(bool "$reachable")"
}

control_test_object() {
  local id="$1"
  local label="$2"
  local service_id="$3"
  local url="$4"
  local reachable="$5"
  printf '{"id":'
  json_string "$id"
  printf ',"label":'
  json_string "$label"
  printf ',"serviceId":'
  json_string "$service_id"
  printf ',"url":'
  json_string "$url"
  printf ',"required":false,"reachable":%s}' "$(bool "$reachable")"
}

readiness_object() {
  local id="$1"
  local label="$2"
  local url="$3"
  local reachable="$4"
  local required="$5"
  local disabled="$6"
  local satisfied=0

  if [ "$disabled" = "1" ] || [ "$reachable" = "1" ]; then
    satisfied=1
  fi

  printf '{"id":'
  json_string "$id"
  printf ',"label":'
  json_string "$label"
  printf ',"url":'
  json_string "$url"
  printf ',"required":%s,"disabled":%s,"reachable":%s,"satisfied":%s}' \
    "$(bool "$required")" "$(bool "$disabled")" "$(bool "$reachable")" "$(bool "$satisfied")"
}

service_manager_dir="$(component_dir_from_env "${SMALLPHONEAI_SERVICE_MANAGER_DIR:-}" service-manager /root/projects/service-manager)"
cc_connect_dir="$(component_dir_from_env "${SMALLPHONEAI_CC_CONNECT_DIR:-}" openhouse-connect /root/openhouse-connect-fresh /root/cc-connect-fresh)"
smallphone_dir="$(component_dir_from_env "${SMALLPHONEAI_SMALLPHONE_DIR:-}" smallphone-active /root/projects/smallphone/smallphone-active)"

sm_url="${SERVICE_MANAGER_URL:-http://127.0.0.1:20087}"
cc_host="${SMALLPHONEAI_CC_CONNECT_HOST:-127.0.0.1}"
cc_bridge_port="${SMALLPHONEAI_CC_CONNECT_BRIDGE_PORT:-21010}"
cc_management_port="${SMALLPHONEAI_CC_CONNECT_MANAGEMENT_PORT:-21020}"
cc_url="bridge=${cc_host}:${cc_bridge_port}, management=${cc_host}:${cc_management_port}"
smallphone_core_url="${SMALLPHONEAI_SMALLPHONE_CORE_URL:-http://127.0.0.1:22000/}"
smallphone_url="${SMALLPHONEAI_SMALLPHONE_URL:-http://127.0.0.1:22082/}"
likegirl_url="${SMALLPHONEAI_LIKEGIRL_URL:-http://127.0.0.1:23003/}"
likegirl_clone_url="${SMALLPHONEAI_LIKEGIRL_CLONE_URL:-http://127.0.0.1:23008/}"
cc_connect_disabled=0
if is_truthy "${SMALLPHONEAI_CC_CONNECT_DISABLED:-${SMALLPHONEAI_DISABLE_CC_CONNECT:-0}}"; then
  cc_connect_disabled=1
fi
cc_connect_enabled=1
cc_connect_required=1
if [ "$cc_connect_disabled" = "1" ]; then
  cc_connect_enabled=0
  cc_connect_required=0
fi

sm_reachable="$(probe_url "$sm_url/api/v1/health")"
if [ "$sm_reachable" != "1" ]; then
  sm_reachable="$(probe_url "$sm_url/")"
fi
cc_bridge_reachable="$(probe_tcp "$cc_host" "$cc_bridge_port")"
cc_management_reachable="$(probe_tcp "$cc_host" "$cc_management_port")"
cc_reachable=0
if [ "$cc_bridge_reachable" = "1" ] && [ "$cc_management_reachable" = "1" ]; then
  cc_reachable=1
fi
smallphone_core_reachable="$(probe_url "$smallphone_core_url")"
smallphone_reachable="$(probe_url "$smallphone_url")"
likegirl_reachable="$(probe_url "$likegirl_url")"
likegirl_clone_reachable="$(probe_url "$likegirl_clone_url")"
cc_connect_satisfied="$cc_reachable"
if [ "$cc_connect_disabled" = "1" ]; then
  cc_connect_satisfied=1
fi
ready=0
if [ "$sm_reachable" = "1" ] \
  && [ "$smallphone_reachable" = "1" ] \
  && [ "$smallphone_core_reachable" = "1" ] \
  && [ "$cc_connect_satisfied" = "1" ]; then
  ready=1
fi

state="missing"
if [ "$ready" = "1" ]; then
  state="ready"
elif [ "$sm_reachable" = "1" ] || [ -d "$service_manager_dir" ] || [ -d "$cc_connect_dir" ] || [ -d "$smallphone_dir" ]; then
  state="partial"
fi

printf '{"schema":1,"product":"SmallPhoneAI","state":'
json_string "$state"
printf ',"runtime":'
json_string "$(detect_runtime)"
printf ',"ready":%s' "$(bool "$ready")"
printf ',"completeSignaturePass":%s' "$(bool "$bootstrap_ai_signature_complete")"
printf ',"full_health_check_due":%s' "$(bool "$full_health_check_due")"
printf ',"bootstrap_ai_signature_complete":%s,"bootstrap_ai_signature_status":' "$(bool "$bootstrap_ai_signature_complete")"
json_string "$bootstrap_ai_signature_status"
printf ',"fullHealthCheckDue":%s' "$(bool "$full_health_check_due")"
printf ',"readiness":{"ready":%s,"requirements":[' "$(bool "$ready")"
readiness_object "service-manager" "service-manager API" "$sm_url" "$sm_reachable" "1" "0"
printf ','
readiness_object "smallphone" "SmallPhone frontend" "$smallphone_url" "$smallphone_reachable" "1" "0"
printf ','
readiness_object "smallphone-core" "SmallPhone core API" "$smallphone_core_url" "$smallphone_core_reachable" "1" "0"
printf ','
readiness_object "cc-connect-bridge" "cc-connect/openhouse-connect bridge and management" "$cc_url" "$cc_reachable" "$cc_connect_required" "$cc_connect_disabled"
printf ']}'
printf ',"components":['
component_object "service-manager" "service-manager" "$service_manager_dir"
printf ','
component_object "cc-connect" "cc-connect/openhouse-connect" "$cc_connect_dir" "$cc_connect_enabled"
printf ','
component_object "smallphone" "SmallPhone" "$smallphone_dir"
printf '],"ports":['
port_object "service-manager" "$sm_url" "$sm_reachable"
printf ','
port_object "cc-connect-bridge" "tcp://${cc_host}:${cc_bridge_port}" "$cc_bridge_reachable" "$cc_connect_enabled"
printf ','
port_object "cc-connect-management" "tcp://${cc_host}:${cc_management_port}" "$cc_management_reachable" "$cc_connect_enabled"
printf ','
port_object "smallphone-core" "$smallphone_core_url" "$smallphone_core_reachable"
printf ','
port_object "smallphone" "$smallphone_url" "$smallphone_reachable"
printf ','
port_object "smallphone-likegirl" "$likegirl_url" "$likegirl_reachable"
printf ','
port_object "smallphone-likegirl-clone" "$likegirl_clone_url" "$likegirl_clone_reachable"
printf '],"controlTests":['
control_test_object "smallphone-likegirl" "smallphone-likegirl control test" "smallphone-standalone-like-girl" "$likegirl_url" "$likegirl_reachable"
printf ','
control_test_object "smallphone-likegirl-clone" "smallphone-likegirl clone control test" "smallphone-standalone-like-girl-clone" "$likegirl_clone_url" "$likegirl_clone_reachable"
printf '],"healthSignatures":'
source_health_signatures_object
printf ',"fullHealthCheck":'
source_full_health_check_object
printf ',"healthCheck":'
health_check_object
printf ',"actions":{"install":["bash","bootstrap.sh","install"],"check":["bash","bootstrap.sh","check"],"status":["bash","bootstrap.sh","status"],"start":["bash","bootstrap.sh","start"],"repair":["bash","bootstrap.sh","repair"],"recordFullHealthCheck":["bash","bootstrap.sh","record-full-health-check"],"setFullHealthCheckInterval":["bash","bootstrap.sh","set-full-health-check-interval"],"signFirstBootstrapAi":["bash","bootstrap.sh","sign-first-bootstrap-ai"],"signSecondBootstrapAi":["bash","bootstrap.sh","sign-second-bootstrap-ai"]}}\n'
