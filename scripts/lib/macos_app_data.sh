#!/usr/bin/env bash
# Shared macOS local-data helpers for DeepSeekChat (start-devices / build_macos).
#
# Hive boxes live under the app sandbox Documents/:
#   app_settings.hive  → API Key / 登录态 / 其它设置
#   chat_sessions.hive → 会话与分组
#
# shellcheck shell=bash

APP_NAME="${APP_NAME:-DeepSeekChat}"
# 当前正式 Bundle ID（见 macos/Runner/Configs/AppInfo.xcconfig）
APP_ID="${APP_ID:-com.deepseek.deepseekTool}"

if [[ -z "${LEGACY_APP_IDS+x}" ]] || [[ ${#LEGACY_APP_IDS[@]} -eq 0 ]]; then
  LEGACY_APP_IDS=(
    "com.deepseek.deepseek_tool"
    "com.example.app"
    "com.notes.team"
  )
fi

# 本机是否已完成过至少一次正式打包（区分「首次打包」与「更新覆盖」）
PACK_MARKER_DIR="${PACK_MARKER_DIR:-${HOME}/.cache/deepseekclient}"
PACK_MARKER_FILE="${PACK_MARKER_FILE:-${PACK_MARKER_DIR}/macos_packaged.once}"

rm_if_exists() {
  local path="$1"
  local child
  [[ -e "$path" || -L "$path" ]] || return 0

  # 从 DMG / 隔离区打开的 app 写入的文件常带 quarantine，整目录 rm -rf 会失败。
  if command -v xattr >/dev/null 2>&1; then
    xattr -cr "$path" 2>/dev/null || true
  fi

  if rm -rf "$path" 2>/dev/null; then
    echo "已清除: $path"
    return 0
  fi

  # 回退：逐个删内容（沙盒 Documents 等常见场景）
  if [[ -d "$path" ]]; then
    for child in "$path"/* "$path"/.[!.]* "$path"/..?*; do
      [[ -e "$child" || -L "$child" ]] || continue
      if command -v xattr >/dev/null 2>&1; then
        xattr -cr "$child" 2>/dev/null || true
      fi
      rm -rf "$child" 2>/dev/null || true
    done
    if [[ -z "$(ls -A "$path" 2>/dev/null || true)" ]]; then
      echo "已清除内容: $path"
      return 0
    fi
  fi

  echo "warn: 无法清除: $path" >&2
  return 1
}

find_sandbox_containers_for_id() {
  local bundle_id="$1"
  local containers_root="${HOME}/Library/Containers"

  [[ -d "$containers_root" ]] || return 0

  if [[ -d "${containers_root}/${bundle_id}/Data" ]]; then
    echo "${containers_root}/${bundle_id}"
  fi

  local dir
  for dir in "${containers_root}"/*; do
    [[ -d "$dir" ]] || continue
    [[ "$(basename "$dir")" == "$bundle_id" ]] && continue
    if [[ -f "${dir}/Data/Library/Preferences/${bundle_id}.plist" ]] ||
      [[ -d "${dir}/Data/Library/Application Support/${bundle_id}" ]]; then
      echo "$dir"
    fi
  done
}

wipe_sandbox_data_dir() {
  local data="$1"
  [[ -d "$data" ]] || return 0

  rm_if_exists "${data}/Library/Preferences"
  rm_if_exists "${data}/Library/Application Support"
  rm_if_exists "${data}/Library/Caches"
  rm_if_exists "${data}/Library/HTTPStorages"
  rm_if_exists "${data}/Library/Cookies"
  rm_if_exists "${data}/Library/Saved Application State"
  rm_if_exists "${data}/Documents"
  rm_if_exists "${data}/Downloads"
  rm_if_exists "${data}/tmp"
  mkdir -p "${data}/tmp"
}

wipe_prefs_domain() {
  local bundle_id="$1"
  if defaults read "$bundle_id" >/dev/null 2>&1; then
    if defaults delete "$bundle_id" 2>/dev/null; then
      echo "已清除 defaults: $bundle_id"
    else
      echo "warn: defaults delete 失败: $bundle_id" >&2
    fi
  fi
  rm_if_exists "${HOME}/Library/Preferences/${bundle_id}.plist"
}

wipe_macos_bundle_id_data() {
  local bundle_id="$1"
  local container

  while IFS= read -r container; do
    [[ -n "$container" ]] || continue
    echo "--> 沙盒容器: $container"
    wipe_sandbox_data_dir "${container}/Data"
  done < <(find_sandbox_containers_for_id "$bundle_id")

  wipe_prefs_domain "$bundle_id"
  rm_if_exists "${HOME}/Library/Application Support/${bundle_id}"
  rm_if_exists "${HOME}/Library/Caches/${bundle_id}"
  rm_if_exists "${HOME}/Library/Saved Application State/${bundle_id}.savedState"
}

wipe_macos_app_data() {
  echo "==> 清除 DeepSeekChat 本地数据（macOS）…"
  wipe_macos_bundle_id_data "$APP_ID"
  local legacy
  for legacy in "${LEGACY_APP_IDS[@]}"; do
    [[ "$legacy" == "$APP_ID" ]] && continue
    wipe_macos_bundle_id_data "$legacy"
  done
  rm_if_exists "${HOME}/Downloads/${APP_NAME}"
  rm_if_exists "${HOME}/Documents/${APP_NAME}"
  rm_if_exists "${HOME}/Documents/deepseek_partial"
  local tmp="${TMPDIR:-/tmp}"
  rm_if_exists "${tmp}/${APP_NAME}"
  rm_if_exists "${tmp}/deepseek_partial"
  echo "==> 本地数据已清除"
}

macos_app_is_running() {
  pgrep -xq "${APP_NAME}" 2>/dev/null
}

stop_macos_app() {
  if macos_app_is_running; then
    echo "==> 关闭正在运行的 ${APP_NAME}…"
    pkill -x "${APP_NAME}" || true
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
      macos_app_is_running || return 0
      sleep 0.5
    done
    # 温和退出未果时再强杀一次
    pkill -9 -x "${APP_NAME}" 2>/dev/null || true
    sleep 1
  fi
}

# 打包阶段：若 app 仍在运行，只提示一句，不强制退出、不中断打包。
warn_if_macos_app_running_during_pack() {
  if macos_app_is_running; then
    echo "==> 提示：${APP_NAME} 正在运行，打包将继续（不强制退出）。"
  fi
}

# 弹框询问是否关闭 app 以便更新到「应用程序」。
# 返回 0 = 用户选「是」（关闭并更新）；1 = 用户选「否」（取消本次更新）。
prompt_quit_macos_app_for_update() {
  local answer
  answer="$(osascript 2>/dev/null <<EOF
try
  set theAnswer to button returned of (display dialog ¬
    "检测到 ${APP_NAME} 正在运行。" & return & ¬
    "是否关闭 ${APP_NAME} 并更新到「应用程序」？" ¬
    buttons {"否", "是"} default button "是" with icon caution ¬
    with title "${APP_NAME} 更新")
  return theAnswer
on error
  return "否"
end try
EOF
)" || true

  [[ "$(printf '%s' "$answer" | tr -d '\r')" == "是" ]]
}

# 将打包好的 .app 更新到 /Applications。
# - 未运行：直接覆盖安装
# - 正在运行：弹框；是 → 关闭后更新；否 → 取消本次更新
# Env: SKIP_INSTALL_APPS=1 跳过安装到「应用程序」
install_macos_app_to_applications() {
  local src_app="${1:-}"
  local dest="/Applications/${APP_NAME}.app"

  if [[ "${SKIP_INSTALL_APPS:-0}" == "1" ]]; then
    echo "==> SKIP_INSTALL_APPS=1：跳过更新「应用程序」"
    return 0
  fi

  [[ -n "$src_app" && -d "$src_app" ]] || {
    echo "warn: 无可用的 .app，跳过更新「应用程序」" >&2
    return 0
  }

  if macos_app_is_running; then
    if [[ ! -t 0 ]] && [[ "${FORCE_INSTALL_APPS:-0}" != "1" ]]; then
      echo "==> 提示：${APP_NAME} 正在运行，且当前非交互环境，已跳过更新「应用程序」。请退出应用后手动拖入 /Applications。"
      return 0
    fi
    if ! prompt_quit_macos_app_for_update; then
      echo "==> 已取消本次更新。请手动退出 ${APP_NAME} 后，再将新版本拖入「应用程序」。"
      return 0
    fi
    stop_macos_app
  fi

  echo "==> 更新到「应用程序」→ ${dest}"
  if [[ -e "$dest" ]]; then
    if command -v xattr >/dev/null 2>&1; then
      xattr -cr "$dest" 2>/dev/null || true
    fi
    rm -rf "$dest" 2>/dev/null || true
  fi

  local tmp="${dest}.new.$$"
  rm -rf "$tmp" 2>/dev/null || true
  if ! cp -R "$src_app" "$tmp" 2>/dev/null; then
    echo "warn: 复制到临时目录失败，跳过更新「应用程序」" >&2
    rm -rf "$tmp" 2>/dev/null || true
    return 0
  fi
  if ! mv "$tmp" "$dest" 2>/dev/null; then
    echo "warn: 无法写入 ${dest}，跳过本次更新" >&2
    rm -rf "$tmp" 2>/dev/null || true
    return 0
  fi
  if command -v xattr >/dev/null 2>&1; then
    xattr -cr "$dest" 2>/dev/null || true
  fi
  echo "==> 已更新：${dest}"
}

macos_pack_marker_exists() {
  [[ -f "$PACK_MARKER_FILE" ]]
}

mark_macos_packaged() {
  mkdir -p "$PACK_MARKER_DIR"
  date -u +'%Y-%m-%dT%H:%M:%SZ' >"$PACK_MARKER_FILE"
}

# 更新覆盖：保留 app_settings.hive（登录 / API Key），清除会话 box。
preserve_macos_credentials_only() {
  echo "==> 更新打包：保留登录信息与 DeepSeek API Key，清除会话等其它本地数据…"
  local bundle_ids=("$APP_ID" "${LEGACY_APP_IDS[@]}")
  local bundle_id container docs already
  local seen_list=""

  for bundle_id in "${bundle_ids[@]}"; do
    already=0
    case " ${seen_list} " in
      *" ${bundle_id} "*) already=1 ;;
    esac
    [[ "$already" -eq 1 ]] && continue
    seen_list="${seen_list} ${bundle_id}"

    while IFS= read -r container; do
      [[ -n "$container" ]] || continue
      docs="${container}/Data/Documents"
      [[ -d "$docs" ]] || continue
      echo "--> 保留凭证: $docs"
      # 显式删会话 Hive；保留 app_settings.hive / .lock
      rm_if_exists "${docs}/chat_sessions.hive"
      rm_if_exists "${docs}/chat_sessions.lock"
      rm_if_exists "${container}/Data/Library/Caches"
      rm_if_exists "${container}/Data/Library/HTTPStorages"
      rm_if_exists "${container}/Data/Library/Cookies"
      rm_if_exists "${container}/Data/tmp"
      mkdir -p "${container}/Data/tmp"
    done < <(find_sandbox_containers_for_id "$bundle_id")
  done

  rm_if_exists "${HOME}/Documents/deepseek_partial"
  local tmp="${TMPDIR:-/tmp}"
  rm_if_exists "${tmp}/${APP_NAME}"
  rm_if_exists "${tmp}/deepseek_partial"
  echo "==> 已保留 app_settings（登录 / API Key），会话数据已清除"
}

# 打包完成后的本机数据处理：
# - 本机第一次打包：全量清空 → 打开 app 无数据
# - 之后更新覆盖：保留全部本地数据（含登录 / API Key）
# - WIPE=1：强制全量清空
# - KEEP_DATA=1：完全不动本地数据
# - CLEAR_SESSIONS=1：更新时只清会话，仍保留登录 / API Key
# - 若 app 仍在运行：只提示并跳过会改动本地数据的操作（不强制退出）
apply_macos_pack_data_policy() {
  if [[ "${KEEP_DATA:-0}" == "1" ]]; then
    echo "==> KEEP_DATA=1：跳过本地数据处理"
    mark_macos_packaged
    return 0
  fi

  local need_mutate=0
  if [[ "${WIPE:-0}" == "1" ]] || ! macos_pack_marker_exists || [[ "${CLEAR_SESSIONS:-0}" == "1" ]]; then
    need_mutate=1
  fi

  if [[ "$need_mutate" -eq 1 ]] && macos_app_is_running; then
    echo "==> 提示：${APP_NAME} 正在运行，跳过本地数据清理（不强制退出）。"
    mark_macos_packaged
    return 0
  fi

  if [[ "${WIPE:-0}" == "1" ]] || ! macos_pack_marker_exists; then
    if [[ "${WIPE:-0}" == "1" ]]; then
      echo "==> WIPE=1：强制清除全部本地数据"
    else
      echo "==> 本机首次打包：清除全部本地数据（无登录 / 无 API Key / 无会话）"
    fi
    wipe_macos_app_data
    mark_macos_packaged
    return 0
  fi

  if [[ "${CLEAR_SESSIONS:-0}" == "1" ]]; then
    echo "==> 本机更新打包：CLEAR_SESSIONS=1，保留登录 / API Key，清除会话"
    preserve_macos_credentials_only
  else
    echo "==> 本机更新打包：保留登录信息与 DeepSeek API Key（本地数据不动）"
  fi
  mark_macos_packaged
}
