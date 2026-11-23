#!/usr/bin/env bash
# 一键启动 DeepSeekChat：无参数时直接列出所有可运行设备（桌面 / Android / iOS）。
#
# Usage:
#   ./scripts/start-devices.sh                 # 列出全部可用设备并交互选择
#   ./scripts/start-devices.sh macos
#   ./scripts/start-devices.sh windows
#   ./scripts/start-devices.sh linux
#   ./scripts/start-devices.sh android
#   ./scripts/start-devices.sh android -d <id>
#   ./scripts/start-devices.sh ios
#   ./scripts/start-devices.sh ios --ipad
#   ./scripts/start-devices.sh ios -d <id>
#   WIPE=1 ./scripts/start-devices.sh macos   # 需要时再清本地数据
#   EXTRA_ARGS=--release ./scripts/start-devices.sh android
#
# Env:
#   WIPE=1               启动前清除本地数据（默认保留登录 / API Key 等）
#   SKIP_WIPE=1          兼容旧用法；与默认行为相同（保留数据）
#   SKIP_PUB_GET=1       跳过 flutter pub get
#   EXTRA_ARGS=          追加传给 flutter run 的参数

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ID="com.deepseek.deepseek_tool"
APP_NAME="DeepSeekChat"
BINARY_NAME="deepseek_tool"
# iOS 仍为 com.notes.team；macOS 为 com.deepseek.deepseekTool
LEGACY_APP_IDS=("com.example.app" "com.notes.team" "com.deepseek.deepseekTool")

die() {
  echo "error: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "找不到命令：$1（请先安装并加入 PATH）"
}

rm_if_exists() {
  local path="$1"
  if [[ -e "$path" ]]; then
    if rm -rf "$path" 2>/dev/null; then
      echo "已清除: $path"
    else
      echo "warn: 无法清除: $path" >&2
    fi
  fi
}

# 默认保留本地数据（登录态 / API Key）。仅 WIPE=1 时清除。
# SKIP_WIPE=1 为旧用法，与默认相同。
should_wipe() {
  [[ "${WIPE:-0}" == "1" ]] && [[ "${SKIP_WIPE:-0}" != "1" ]]
}

detect_host_os() {
  case "$(uname -s 2>/dev/null || echo unknown)" in
    Darwin) echo "macos" ;;
    Linux)
      if grep -qi microsoft /proc/version 2>/dev/null || [[ -n "${WSL_DISTRO_NAME:-}" ]]; then
        echo "linux"
      else
        echo "linux"
      fi
      ;;
    MINGW*|MSYS*|CYGWIN*) echo "windows" ;;
    *) echo "unknown" ;;
  esac
}

# ── Flutter PATH（Windows / Git Bash 兜底）────────────────────────────────────

to_unix_path() {
  local p="$1"
  [[ -z "$p" ]] && return 0
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -u "$p"
    return 0
  fi
  if [[ "$p" =~ ^([A-Za-z]):[\\/](.*)$ ]]; then
    local drive="${BASH_REMATCH[1],,}"
    local rest="${BASH_REMATCH[2]//\\//}"
    echo "/${drive}/${rest}"
    return 0
  fi
  echo "$p"
}

ensure_flutter_in_path() {
  if command -v flutter >/dev/null 2>&1; then
    return 0
  fi

  local candidates=(
    "${HOME}/flutter/bin"
    "${HOME}/develop/flutter/bin"
    "${HOME}/fvm/default/bin"
    "${LOCALAPPDATA:-}/flutter/bin"
    "/c/flutter/bin"
    "/c/src/flutter/bin"
  )
  local dir
  for dir in "${candidates[@]}"; do
    [[ -z "$dir" ]] && continue
    if [[ -x "$dir/flutter" || -f "$dir/flutter.bat" ]]; then
      export PATH="$dir:$PATH"
      echo "==> Loaded Flutter from $dir"
      command -v flutter >/dev/null 2>&1 && return 0
    fi
  done

  if command -v where.exe >/dev/null 2>&1; then
    local found
    found="$(where.exe flutter 2>/dev/null | head -n1 | tr -d '\r')"
    if [[ -n "$found" ]]; then
      dir="$(to_unix_path "$(dirname "$found")")"
      if [[ -n "$dir" && ( -x "$dir/flutter" || -f "$dir/flutter.bat" ) ]]; then
        export PATH="$dir:$PATH"
        echo "==> Loaded Flutter from $dir"
        command -v flutter >/dev/null 2>&1 && return 0
      fi
    fi
  fi

  return 1
}

require_flutter() {
  ensure_flutter_in_path || die "找不到 flutter（请先安装 Flutter 并加入 PATH）"
}

maybe_pub_get() {
  if [[ "${SKIP_PUB_GET:-0}" != "1" ]]; then
    echo "==> flutter pub get"
    flutter pub get
  fi
}

run_flutter() {
  # shellcheck disable=SC2086
  flutter run "$@" ${EXTRA_ARGS:-} ${FLUTTER_ARGS[@]+"${FLUTTER_ARGS[@]}"}
}

# ── macOS wipe / stop ─────────────────────────────────────────────────────────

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

stop_macos_app() {
  if pgrep -xq "${APP_NAME}" 2>/dev/null; then
    echo "==> 关闭正在运行的 ${APP_NAME}…"
    pkill -x "${APP_NAME}" || true
    sleep 2
  fi
}

# ── Linux wipe / stop ─────────────────────────────────────────────────────────

wipe_linux_app_data() {
  echo "==> 清除 DeepSeekChat 本地数据（Linux）…"
  local xdg_data="${XDG_DATA_HOME:-${HOME}/.local/share}"
  local xdg_config="${XDG_CONFIG_HOME:-${HOME}/.config}"
  local xdg_cache="${XDG_CACHE_HOME:-${HOME}/.cache}"

  rm_if_exists "${xdg_data}/${APP_ID}"
  rm_if_exists "${xdg_config}/${APP_ID}"
  rm_if_exists "${xdg_cache}/${APP_ID}"
  rm_if_exists "${xdg_data}/${BINARY_NAME}"
  rm_if_exists "${xdg_config}/${BINARY_NAME}"
  rm_if_exists "${xdg_cache}/${BINARY_NAME}"
  rm_if_exists "${HOME}/Downloads/${APP_NAME}"
  rm_if_exists "${HOME}/Documents/${APP_NAME}"
  rm_if_exists "${HOME}/Documents/deepseek_partial"
  local tmp="${TMPDIR:-/tmp}"
  rm_if_exists "${tmp}/${APP_NAME}"
  rm_if_exists "${tmp}/deepseek_partial"
  rm_if_exists "/tmp/${APP_NAME}"
  rm_if_exists "/tmp/deepseek_partial"
  echo "==> 本地数据已清除"
}

stop_linux_app() {
  if pgrep -x "${BINARY_NAME}" >/dev/null 2>&1; then
    echo "==> 关闭正在运行的 ${BINARY_NAME}…"
    pkill -x "${BINARY_NAME}" || true
    sleep 1
  fi
}

# ── Windows wipe / stop ───────────────────────────────────────────────────────

wipe_windows_app_data() {
  echo "==> Clearing DeepSeekChat local data (Windows)..."
  local appdata localappdata userprofile tempdir
  appdata="$(to_unix_path "${APPDATA:-}")"
  localappdata="$(to_unix_path "${LOCALAPPDATA:-}")"
  userprofile="$(to_unix_path "${USERPROFILE:-$HOME}")"
  tempdir="$(to_unix_path "${TEMP:-${TMP:-/tmp}}")"

  [[ -n "$appdata" ]] && rm_if_exists "${appdata}/${APP_ID}"
  [[ -n "$localappdata" ]] && rm_if_exists "${localappdata}/${APP_ID}"
  [[ -n "$appdata" ]] && rm_if_exists "${appdata}/${APP_NAME}"
  [[ -n "$localappdata" ]] && rm_if_exists "${localappdata}/${APP_NAME}"
  [[ -n "$userprofile" ]] && rm_if_exists "${userprofile}/Downloads/${APP_NAME}"
  [[ -n "$userprofile" ]] && rm_if_exists "${userprofile}/Documents/${APP_NAME}"
  [[ -n "$userprofile" ]] && rm_if_exists "${userprofile}/Documents/deepseek_partial"
  [[ -n "$tempdir" ]] && rm_if_exists "${tempdir}/${APP_NAME}"
  [[ -n "$tempdir" ]] && rm_if_exists "${tempdir}/deepseek_partial"
  echo "==> Local data cleared"
}

stop_windows_app() {
  if command -v taskkill.exe >/dev/null 2>&1; then
    if tasklist.exe 2>/dev/null | grep -qi "${BINARY_NAME}\\.exe"; then
      echo "==> Stopping running ${BINARY_NAME}..."
      taskkill.exe //F //IM "${BINARY_NAME}.exe" >/dev/null 2>&1 || true
      sleep 1
    fi
  fi
}

# ── Desktop runners ───────────────────────────────────────────────────────────

start_macos() {
  [[ "$(detect_host_os)" == "macos" ]] || die "当前系统不是 macOS，无法启动 macOS 桌面端"
  require_flutter
  cd "$ROOT_DIR"
  stop_macos_app
  if should_wipe; then
    wipe_macos_app_data
  else
    echo "==> 保留本地数据（登录 / API Key 等）；需要清数据时设 WIPE=1"
  fi
  maybe_pub_get
  echo "==> 启动 macOS 客户端…"
  run_flutter -d macos
}

start_linux() {
  local host
  host="$(detect_host_os)"
  [[ "$host" == "linux" ]] || die "当前系统不是 Linux，无法启动 Linux 桌面端"
  require_flutter
  cd "$ROOT_DIR"
  stop_linux_app
  if should_wipe; then
    wipe_linux_app_data
  else
    echo "==> 保留本地数据（登录 / API Key 等）；需要清数据时设 WIPE=1"
  fi
  maybe_pub_get
  echo "==> 启动 Linux 客户端…"
  run_flutter -d linux
}

start_windows() {
  local host
  host="$(detect_host_os)"
  [[ "$host" == "windows" ]] || die "当前系统不是 Windows（请用 Git Bash 运行），无法启动 Windows 桌面端"
  require_flutter
  cd "$ROOT_DIR"
  echo "==> Project dir: $ROOT_DIR"
  stop_windows_app
  if should_wipe; then
    wipe_windows_app_data
  else
    echo "==> Keeping local data (login / API Key); set WIPE=1 to clear"
  fi
  maybe_pub_get
  echo "==> Starting Windows client..."
  run_flutter -d windows
}

# ── Android（自动选设备）──────────────────────────────────────────────────────

is_android_emulator() {
  local id="$1"
  [[ "$id" == emulator-* ]] || [[ "$id" == *emulator* ]]
}

pick_android_device() {
  require_flutter
  local line id
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    id="$(echo "$line" | awk -F '•' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}')"
    case "$line" in
      *android*|*Android*)
        echo "$id"
        return 0
        ;;
    esac
  done < <(flutter devices 2>/dev/null | grep -E '•' || true)
  return 1
}

wipe_android_app_data() {
  local device_id="${1:-}"
  if ! command -v adb >/dev/null 2>&1; then
    echo "warn: 未找到 adb，跳过 Android 清数据" >&2
    return 0
  fi
  echo "==> 清除 Android 应用数据（pm clear ${APP_ID}）…"
  local adb_args=()
  if [[ -n "$device_id" ]] && ! is_android_emulator "$device_id"; then
    adb_args=(-s "$device_id")
  elif [[ -n "$device_id" ]]; then
    adb_args=(-s "$device_id")
  fi
  if adb "${adb_args[@]}" shell pm clear "$APP_ID" >/dev/null 2>&1; then
    echo "==> Android 应用数据已清除"
  else
    echo "warn: pm clear 失败（设备未连接或 App 未安装，可忽略）" >&2
  fi
}

start_android() {
  require_flutter
  cd "$ROOT_DIR"

  local device_id="${USER_DEVICE:-}"
  local device_args=()

  if [[ -n "$device_id" ]]; then
    device_args=(-d "$device_id")
  else
    if device_id="$(pick_android_device || true)" && [[ -n "$device_id" ]]; then
      device_args=(-d "$device_id")
    fi
  fi

  if should_wipe; then
    wipe_android_app_data "$device_id"
  else
    echo "==> 保留本地数据（登录 / API Key 等）；需要清数据时设 WIPE=1"
  fi

  maybe_pub_get

  if [[ -n "$device_id" ]]; then
    echo "==> 目标设备: ${device_id}"
  else
    echo "==> 未检测到 Android 设备，将交给 flutter 自行选择（也可传 -d <id>）"
  fi
  echo "==> 启动 Android 客户端…"
  run_flutter "${device_args[@]}"
}

# ── iOS（列表交互 / --ipad）───────────────────────────────────────────────────

list_ios_devices() {
  require_flutter
  local json
  json="$(flutter devices --machine --device-timeout 5 2>/dev/null || true)"
  [[ -n "$json" ]] || return 1

  python3 -c '
import json, sys
try:
    devices = json.load(sys.stdin)
except Exception:
    sys.exit(1)

rows = []
for d in devices:
    if not d.get("isSupported"):
        continue
    platform = str(d.get("targetPlatform") or "")
    if not platform.startswith("ios"):
        continue
    name = d.get("name") or ""
    name_l = name.lower()
    if "ipad" in name_l:
        kind = "ipad"
    elif "iphone" in name_l:
        kind = "iphone"
    else:
        kind = "ios"
    emu = 1 if d.get("emulator") else 0
    rows.append((d.get("id") or "", name, emu, kind))

if not rows:
    sys.exit(1)

def rank(r):
    _id, name, emu, kind = r
    name_l = name.lower()
    wireless = 1 if "wireless" in name_l else 0
    kind_rank = 0 if kind == "iphone" else (1 if kind == "ipad" else 2)
    return (emu, wireless, kind_rank, name_l)

rows.sort(key=rank)
for r in rows:
    print("%s\t%s\t%d\t%s" % r)
' <<<"$json"
}

boot_ipad_simulator() {
  if ! command -v xcrun >/dev/null 2>&1; then
    return 1
  fi

  local udid name
  while IFS=$'\t' read -r udid name; do
    [[ -z "$udid" ]] && continue
    echo "正在启动 iPad 模拟器: ${name} (${udid})"
    xcrun simctl boot "$udid" 2>/dev/null || true
    open -a Simulator --args -CurrentDeviceUDID "$udid" 2>/dev/null || open -a Simulator
    local i
    for ((i = 0; i < 20; i++)); do
      sleep 1
      if list_ios_devices 2>/dev/null | awk -F '\t' -v id="$udid" '$1 == id {found=1} END {exit !found}'; then
        return 0
      fi
      if list_ios_devices 2>/dev/null | grep -qi $'\tipad\t'; then
        return 0
      fi
    done
    return 0
  done < <(
    xcrun simctl list devices available 2>/dev/null | python3 -c '
import re, sys
pat = re.compile(r"^\s*(iPad[^()]*?)\s+\(([0-9A-Fa-f-]+)\)\s+\((Shutdown|Booted)\)")
shutdown, any_ipad = [], []
for line in sys.stdin:
    m = pat.match(line)
    if not m:
        continue
    name, udid, state = m.group(1).strip(), m.group(2), m.group(3)
    row = "%s\t%s" % (udid, name)
    any_ipad.append(row)
    if state == "Shutdown":
        shutdown.append(row)
for row in (shutdown or any_ipad):
    print(row)
    break
'
  )
  return 1
}

lookup_ios_device_meta() {
  local want_id="$1"
  local line
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    if [[ "$(printf '%s' "$line" | cut -f1)" == "$want_id" ]]; then
      printf '%s' "$line"
      return 0
    fi
  done < <(list_ios_devices || true)
  return 1
}

pick_ios_from_list() {
  local prefer="${1:-any}"
  local -a lines=()
  local line
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    if [[ "$prefer" == "ipad" ]]; then
      [[ "$(printf '%s' "$line" | cut -f4)" == "ipad" ]] || continue
    fi
    lines+=("$line")
  done < <(list_ios_devices || true)

  if [[ ${#lines[@]} -eq 0 ]]; then
    return 1
  fi

  if [[ "$prefer" == "ipad" || ${#lines[@]} -eq 1 ]]; then
    {
      echo "可用设备（仅 1 台，自动选择）："
      echo "  1) $(printf '%s' "${lines[0]}" | cut -f2)  ($(printf '%s' "${lines[0]}" | cut -f1))"
      echo ""
    } >&2
    printf '%s' "${lines[0]}"
    return 0
  fi

  {
    echo "检测到以下可连接的 iOS 设备："
    echo ""
    local i kind_label conn
    for i in "${!lines[@]}"; do
      line="${lines[$i]}"
      local id name emu kind
      id="$(printf '%s' "$line" | cut -f1)"
      name="$(printf '%s' "$line" | cut -f2)"
      emu="$(printf '%s' "$line" | cut -f3)"
      kind="$(printf '%s' "$line" | cut -f4)"
      case "$kind" in
        ipad) kind_label="iPad" ;;
        iphone) kind_label="iPhone" ;;
        *) kind_label="iOS" ;;
      esac
      if [[ "$emu" == "1" ]]; then
        conn="模拟器"
      else
        conn="真机"
        case "$name" in
          *[Ww]ireless*) conn="真机(无线)" ;;
        esac
      fi
      printf "  %d) %-28s  %s · %s\n" "$((i + 1))" "$name" "$kind_label" "$conn"
      printf "      id: %s\n" "$id"
    done
    echo ""
    echo "  0) 取消"
    echo ""
  } >&2

  local choice
  while true; do
    read -r -p "请选择设备编号 [1-${#lines[@]}]: " choice </dev/tty
    if [[ "$choice" == "0" ]]; then
      echo "已取消。" >&2
      exit 0
    fi
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#lines[@]} )); then
      printf '%s' "${lines[$((choice - 1))]}"
      return 0
    fi
    echo "无效编号，请重新输入。" >&2
  done
}

wipe_ios_app_data() {
  local device_id="${1:-}"
  local is_emulator="${2:-0}"
  local bundle_ids=("$APP_ID" "${LEGACY_APP_IDS[@]}")
  local bid

  if [[ "$is_emulator" == "1" ]] && command -v xcrun >/dev/null 2>&1; then
    echo "==> 清除 iOS 模拟器应用…"
    for bid in "${bundle_ids[@]}"; do
      if [[ -n "$device_id" ]]; then
        xcrun simctl uninstall "$device_id" "$bid" 2>/dev/null || true
      else
        xcrun simctl uninstall booted "$bid" 2>/dev/null || true
      fi
    done
    echo "==> iOS 模拟器应用数据已清除（若曾安装）"
    return 0
  fi

  if [[ -n "$device_id" ]] && command -v ideviceinstaller >/dev/null 2>&1; then
    echo "==> 真机清数据需重装；尝试卸载…"
    for bid in "${bundle_ids[@]}"; do
      ideviceinstaller -u "$device_id" -U "$bid" 2>/dev/null || true
    done
    return 0
  fi

  echo "==> iOS 真机跳过自动清数据（下次安装会覆盖；需要清数据时设 WIPE=1）"
}

start_ios() {
  [[ "$(detect_host_os)" == "macos" ]] || die "iOS 只能在 macOS 上启动"
  require_flutter
  cd "$ROOT_DIR"

  local device_id="" device_name="" is_emulator=0 device_args=() picked meta

  if [[ -n "${USER_DEVICE:-}" ]]; then
    device_id="$USER_DEVICE"
    device_args=(-d "$device_id")
    if meta="$(lookup_ios_device_meta "$device_id" || true)" && [[ -n "$meta" ]]; then
      device_name="$(printf '%s' "$meta" | cut -f2)"
      is_emulator="$(printf '%s' "$meta" | cut -f3)"
    fi
  elif [[ "${WANT_IPAD:-0}" -eq 1 ]]; then
    echo "一键启动 iPad…"
    if ! picked="$(pick_ios_from_list ipad || true)" || [[ -z "${picked:-}" ]]; then
      echo "flutter devices 未发现 iPad，尝试启动 iPad 模拟器…"
      boot_ipad_simulator || true
      picked="$(pick_ios_from_list ipad || true)"
    fi
    if [[ -z "${picked:-}" ]]; then
      die "未找到可用的 iPad（真机或模拟器）。可先用 Xcode / Simulator 开一台 iPad"
    fi
    device_id="$(printf '%s' "$picked" | cut -f1)"
    device_name="$(printf '%s' "$picked" | cut -f2)"
    is_emulator="$(printf '%s' "$picked" | cut -f3)"
    device_args=(-d "$device_id")
  else
    if ! picked="$(pick_ios_from_list any || true)" || [[ -z "${picked:-}" ]]; then
      die "未检测到可连接的 iOS 设备。请连接真机、打开模拟器，或执行：flutter devices"
    fi
    device_id="$(printf '%s' "$picked" | cut -f1)"
    device_name="$(printf '%s' "$picked" | cut -f2)"
    is_emulator="$(printf '%s' "$picked" | cut -f3)"
    device_args=(-d "$device_id")
  fi

  if should_wipe; then
    wipe_ios_app_data "$device_id" "$is_emulator"
  else
    echo "==> 保留本地数据（登录 / API Key 等）；需要清数据时设 WIPE=1"
  fi

  maybe_pub_get

  local kind="真机"
  [[ "$is_emulator" == "1" ]] && kind="模拟器"
  if [[ -n "$device_name" ]]; then
    echo "==> 目标设备: ${device_name} (${device_id})（${kind}）"
  else
    echo "==> 目标设备: ${device_id}（${kind}）"
  fi
  echo "==> 启动 iOS 客户端…"
  run_flutter "${device_args[@]}"
}

# ── 菜单 / 参数解析 ───────────────────────────────────────────────────────────

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

TARGET=""
WANT_IPAD=0
USER_DEVICE=""
FLUTTER_ARGS=()
HOST_OS="$(detect_host_os)"

parse_args() {
  local prev="" arg
  for arg in "$@"; do
    if [[ "$prev" == "-d" || "$prev" == "--device-id" ]]; then
      USER_DEVICE="$arg"
      prev=""
      continue
    fi
    case "$arg" in
      -h|--help)
        usage
        exit 0
        ;;
      macos|mac|osx|desktop-macos)
        TARGET="macos"
        ;;
      windows|win|desktop-windows)
        TARGET="windows"
        ;;
      linux|desktop-linux)
        TARGET="linux"
        ;;
      android)
        TARGET="android"
        ;;
      ios)
        TARGET="ios"
        ;;
      --ipad|-p)
        WANT_IPAD=1
        ;;
      -d|--device-id)
        prev="$arg"
        ;;
      -d=*|--device-id=*)
        USER_DEVICE="${arg#*=}"
        ;;
      *)
        FLUTTER_ARGS+=("$arg")
        ;;
    esac
  done
  if [[ -n "$prev" ]]; then
    die "参数错误：${prev} 需要跟设备 id"
  fi
}

# 列出全部可运行目标。TSV：platform<TAB>id<TAB>name<TAB>emu(0|1)<TAB>kind
# platform: macos|windows|linux|android|ios
# kind: 用于展示（macOS / Android / iPhone / iPad / …）
list_all_runnable_devices() {
  require_flutter
  local json host_os
  host_os="$(detect_host_os)"
  json="$(flutter devices --machine --device-timeout 5 2>/dev/null || true)"
  if [[ -z "$json" ]]; then
    json="[]"
  fi

  HOST_OS_FOR_PY="$host_os" python3 -c '
import json, os, sys

host = os.environ.get("HOST_OS_FOR_PY", "unknown")
try:
    devices = json.load(sys.stdin)
except Exception:
    devices = []

rows = []
seen = set()

def add(platform, did, name, emu, kind):
    key = (platform, did)
    if not did or key in seen:
        return
    seen.add(key)
    rows.append((platform, did, name, emu, kind))

for d in devices:
    if not d.get("isSupported", True):
        continue
    platform_raw = str(d.get("targetPlatform") or "").lower()
    did = d.get("id") or ""
    name = d.get("name") or did
    emu = 1 if d.get("emulator") else 0
    name_l = name.lower()

    if platform_raw.startswith("android"):
        add("android", did, name, emu, "Android")
    elif platform_raw.startswith("ios"):
        if "ipad" in name_l:
            kind = "iPad"
        elif "iphone" in name_l:
            kind = "iPhone"
        else:
            kind = "iOS"
        add("ios", did, name, emu, kind)
    elif platform_raw in ("darwin", "macos") or did == "macos":
        if host == "macos":
            add("macos", did or "macos", name or "macOS Desktop", 0, "macOS")
    elif platform_raw.startswith("linux") or did == "linux":
        if host == "linux":
            add("linux", did or "linux", name or "Linux Desktop", 0, "Linux")
    elif platform_raw.startswith("windows") or did == "windows":
        if host == "windows":
            add("windows", did or "windows", name or "Windows Desktop", 0, "Windows")

# flutter 未枚举到本机桌面时仍提供入口
desktop = {
    "macos": ("macos", "macos", "macOS Desktop", 0, "macOS"),
    "linux": ("linux", "linux", "Linux Desktop", 0, "Linux"),
    "windows": ("windows", "windows", "Windows Desktop", 0, "Windows"),
}.get(host)
if desktop:
    add(*desktop)

if not rows:
    sys.exit(1)

def rank(r):
    platform, did, name, emu, kind = r
    desk = 0 if platform in ("macos", "windows", "linux") else 1
    wireless = 1 if "wireless" in name.lower() else 0
    kind_rank = {"iPhone": 0, "iPad": 1, "iOS": 2, "Android": 3}.get(kind, 9)
    return (desk, emu, wireless, kind_rank, name.lower())

rows.sort(key=rank)
for r in rows:
    print("%s\t%s\t%s\t%d\t%s" % r)
' <<<"$json"
}

prompt_device() {
  local -a lines=()
  local line
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    lines+=("$line")
  done < <(list_all_runnable_devices || true)

  if [[ ${#lines[@]} -eq 0 ]]; then
    die "未检测到可运行设备。请确认 flutter 可用，并连接真机 / 打开模拟器。"
  fi

  echo "检测到以下可连接的设备："
  echo ""
  local i platform id name emu kind conn
  for i in "${!lines[@]}"; do
    line="${lines[$i]}"
    platform="$(printf '%s' "$line" | cut -f1)"
    id="$(printf '%s' "$line" | cut -f2)"
    name="$(printf '%s' "$line" | cut -f3)"
    emu="$(printf '%s' "$line" | cut -f4)"
    kind="$(printf '%s' "$line" | cut -f5)"
    case "$platform" in
      macos|windows|linux) conn="桌面" ;;
      *)
        if [[ "$emu" == "1" ]]; then
          conn="模拟器"
        else
          conn="真机"
          case "$name" in
            *[Ww]ireless*) conn="真机(无线)" ;;
          esac
        fi
        ;;
    esac
    printf "  %d) %-28s  %s · %s\n" "$((i + 1))" "$name" "$kind" "$conn"
    printf "      id: %s\n" "$id"
  done
  echo ""
  echo "  0) 取消"
  echo ""

  local choice
  while true; do
    # 不用 /dev/tty：本函数不在 $() 里，stdin 即为交互终端
    read -r -p "请选择设备编号 [1-${#lines[@]}]: " choice
    if [[ "$choice" == "0" ]]; then
      echo "已取消。"
      exit 0
    fi
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#lines[@]} )); then
      line="${lines[$((choice - 1))]}"
      TARGET="$(printf '%s' "$line" | cut -f1)"
      USER_DEVICE="$(printf '%s' "$line" | cut -f2)"
      return 0
    fi
    echo "无效编号，请重新输入。"
  done
}

main() {
  parse_args "$@"

  # --ipad 隐含 ios（可跳过设备菜单）
  if [[ "$WANT_IPAD" -eq 1 ]]; then
    TARGET="ios"
  fi

  if [[ -z "$TARGET" ]]; then
    # 无平台参数：直接列出全部可运行设备
    prompt_device
  fi

  case "$TARGET" in
    macos) start_macos ;;
    windows) start_windows ;;
    linux) start_linux ;;
    android) start_android ;;
    ios) start_ios ;;
    *)
      die "未知目标：$TARGET（支持 macos|windows|linux|android|ios）"
      ;;
  esac
}

main "$@"
