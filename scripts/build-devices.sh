#!/usr/bin/env bash
# DeepSeekChat 一键多端打包（交互选择平台与产物格式）。
#
# Usage:
#   ./scripts/build-devices.sh                         # 交互选择平台与格式
#   ./scripts/build-devices.sh macos                   # 再交互选择 app / pkg / dmg
#   ./scripts/build-devices.sh macos dmg
#   ./scripts/build-devices.sh windows zip
#   ./scripts/build-devices.sh android apk
#   ./scripts/build-devices.sh ios ipa
#   ./scripts/build-devices.sh ios ipa --export-method ad-hoc
#   ./scripts/build-devices.sh all                     # 当前主机可打的全部平台（默认格式）
#   ./scripts/build-devices.sh --platform android --format aab --open
#   ./scripts/build-devices.sh --build-name 1.2.0 --build-number 42 macos pkg
#
# Env:
#   SKIP_PUB_GET=1       跳过 flutter pub get
#   OUTPUT_DIR=          覆盖默认输出根目录（默认 dist/<platform>）
#   OPEN=1               打包完成后打开输出目录
#   INNO_SETUP_ISCC=     Windows 下 Inno Setup 编译器路径（打 exe 安装包时）
#   IOS_EXPORT_METHOD=   iOS 导出方式：app-store|ad-hoc|development|enterprise
#   INSTALL_APPS=1       macOS 打包后覆盖更新 /Applications（默认不安装）
#
# 显示名：
#   - 本脚本打包产物：DeepSeekChat
#   - 本地开发 / 测试（start-devices）：DeepSeekChat（开发版）
#
# macOS App 占用：
#   - 打包中若 app 仍在运行：提示一句并继续（不强制退出）
#   - 更新到「应用程序」时若仍在运行：弹框询问是否关闭；否 → 取消本次更新
#
# 产物格式：
#   macOS    → app | pkg | dmg
#   Windows  → zip | exe   （需在 Windows 上执行；exe 需安装 Inno Setup）
#   Android  → apk | aab
#   iOS      → ipa         （需在 macOS + Xcode 签名环境）
#   all      → 按主机依次打可支持平台（默认：macos=dmg, windows=zip, android=apk, ios=ipa）

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DeepSeekChat"
BINARY_NAME="deepseek_tool"
BUNDLE_ID="com.deepseek.deepseekTool"
ANDROID_APP_ID="com.deepseek.deepseek_tool"
IOS_BUNDLE_ID="com.notes.team"

PLATFORM=""
FORMAT=""
OPEN_OUT="${OPEN:-0}"
BUILD_NAME=""
BUILD_NUMBER=""
OUTPUT_DIR="${OUTPUT_DIR:-}"
IOS_EXPORT_METHOD="${IOS_EXPORT_METHOD:-}"

# shellcheck source=lib/app_channel.sh
source "${ROOT_DIR}/scripts/lib/app_channel.sh"

die() {
  echo "error: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "找不到命令：$1（请先安装并加入 PATH）"
}

usage() {
  sed -n '2,37p' "$0" | sed 's/^# \{0,1\}//'
}

detect_host_os() {
  case "$(uname -s 2>/dev/null || echo unknown)" in
    Darwin) echo "macos" ;;
    Linux) echo "linux" ;;
    MINGW*|MSYS*|CYGWIN*) echo "windows" ;;
    *) echo "unknown" ;;
  esac
}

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
    if [[ -x "${dir}/flutter" || -f "${dir}/flutter.bat" ]]; then
      export PATH="${dir}:${PATH}"
      echo "==> Loaded Flutter from ${dir}"
      command -v flutter >/dev/null 2>&1 && return 0
    fi
  done

  if command -v where.exe >/dev/null 2>&1; then
    local found
    found="$(where.exe flutter 2>/dev/null | head -n1 | tr -d '\r')"
    if [[ -n "$found" ]]; then
      dir="$(to_unix_path "$(dirname "$found")")"
      if [[ -n "$dir" && ( -x "${dir}/flutter" || -f "${dir}/flutter.bat" ) ]]; then
        export PATH="${dir}:${PATH}"
        echo "==> Loaded Flutter from ${dir}"
        command -v flutter >/dev/null 2>&1 && return 0
      fi
    fi
  fi
  return 1
}

require_flutter() {
  ensure_flutter_in_path || die "找不到 flutter（请先安装 Flutter 并加入 PATH）"
}

read_pubspec_version() {
  local line name build
  line="$(grep -E '^version:' "${ROOT_DIR}/pubspec.yaml" | head -n1 | awk '{print $2}')"
  [[ -n "$line" ]] || die "无法从 pubspec.yaml 读取 version"
  name="${line%%+*}"
  build="${line##*+}"
  if [[ "$name" == "$line" ]]; then
    build="1"
  fi
  echo "${name} ${build}"
}

resolve_version() {
  local pub_name pub_build
  read -r pub_name pub_build < <(read_pubspec_version)
  BUILD_NAME="${BUILD_NAME:-$pub_name}"
  BUILD_NUMBER="${BUILD_NUMBER:-$pub_build}"
}

maybe_pub_get() {
  if [[ "${SKIP_PUB_GET:-0}" != "1" ]]; then
    echo "==> flutter pub get"
    flutter pub get
  else
    echo "==> SKIP_PUB_GET=1，跳过 flutter pub get"
  fi
}

stamp_now() {
  date +%Y%m%d-%H%M%S
}

default_output_dir() {
  local platform="$1"
  echo "${ROOT_DIR}/dist/${platform}"
}

open_output_dir() {
  local dir="$1"
  [[ "$OPEN_OUT" == "1" ]] || return 0
  case "$(detect_host_os)" in
    macos) open "$dir" ;;
    windows)
      if command -v explorer.exe >/dev/null 2>&1; then
        explorer.exe "$(cygpath -w "$dir" 2>/dev/null || echo "$dir")" || true
      fi
      ;;
    linux) xdg-open "$dir" >/dev/null 2>&1 || true ;;
  esac
}

prompt_choice() {
  # prompt_choice "标题" var_name option1 option2 ...
  local title="$1"
  local __out_var="$2"
  shift 2
  local options=("$@")
  local i choice
  echo ""
  echo "==> ${title}"
  for i in "${!options[@]}"; do
    printf "    %d) %s\n" "$((i + 1))" "${options[$i]}"
  done
  while true; do
    read -r -p "请选择 [1-${#options[@]}]，或 q 退出: " choice
    case "$choice" in
      q|Q)
        echo "==> 已取消"
        exit 0
        ;;
    esac
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#options[@]} )); then
      printf -v "$__out_var" '%s' "${options[$((choice - 1))]}"
      return 0
    fi
    echo "无效选择，请输入 1-${#options[@]}，或 q 退出。"
  done
}

normalize_platform() {
  case "$(echo "$1" | tr '[:upper:]' '[:lower:]')" in
    mac|macos|osx|darwin) echo "macos" ;;
    win|windows) echo "windows" ;;
    android) echo "android" ;;
    ios|iphone|ipad) echo "ios" ;;
    all|全部|所有|所有平台) echo "all" ;;
    *) return 1 ;;
  esac
}

# 当前主机可执行的打包平台（跨机平台会跳过）。
platforms_for_host() {
  case "$(detect_host_os)" in
    macos) echo "macos android ios" ;;
    windows) echo "windows android" ;;
    linux) echo "android" ;;
    *) return 1 ;;
  esac
}

default_format_for_platform() {
  case "$1" in
    macos) echo "dmg" ;;
    windows) echo "zip" ;;
    android) echo "apk" ;;
    ios) echo "ipa" ;;
    *) return 1 ;;
  esac
}

normalize_format() {
  local platform="$1"
  local raw
  raw="$(echo "$2" | tr '[:upper:]' '[:lower:]')"
  case "$platform" in
    macos)
      case "$raw" in
        app|pkg|dmg) echo "$raw" ;;
        *) return 1 ;;
      esac
      ;;
    windows)
      case "$raw" in
        zip|exe) echo "$raw" ;;
        *) return 1 ;;
      esac
      ;;
    android)
      case "$raw" in
        apk|aab|appbundle|bundle)
          if [[ "$raw" == "appbundle" || "$raw" == "bundle" ]]; then
            echo "aab"
          else
            echo "$raw"
          fi
          ;;
        *) return 1 ;;
      esac
      ;;
    ios)
      case "$raw" in
        ipa) echo "ipa" ;;
        *) return 1 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

normalize_ios_export_method() {
  case "$(echo "$1" | tr '[:upper:]' '[:lower:]' | tr '_' '-')" in
    app-store|appstore|store) echo "app-store" ;;
    ad-hoc|adhoc) echo "ad-hoc" ;;
    development|dev) echo "development" ;;
    enterprise) echo "enterprise" ;;
    *) return 1 ;;
  esac
}

formats_for_platform() {
  case "$1" in
    macos) echo "app pkg dmg" ;;
    windows) echo "zip exe" ;;
    android) echo "apk aab" ;;
    ios) echo "ipa" ;;
  esac
}

parse_args() {
  local positional=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      --open)
        OPEN_OUT=1
        ;;
      --platform)
        [[ $# -ge 2 ]] || die "--platform 需要 macos|windows|android|ios|all"
        PLATFORM="$(normalize_platform "$2")" || die "未知平台：$2"
        shift
        ;;
      --platform=*)
        PLATFORM="$(normalize_platform "${1#*=}")" || die "未知平台：${1#*=}"
        ;;
      --format)
        [[ $# -ge 2 ]] || die "--format 需要对应平台的产物格式"
        FORMAT="$2"
        shift
        ;;
      --format=*)
        FORMAT="${1#*=}"
        ;;
      --export-method)
        [[ $# -ge 2 ]] || die "--export-method 需要 app-store|ad-hoc|development|enterprise"
        IOS_EXPORT_METHOD="$(normalize_ios_export_method "$2")" || die "未知 iOS 导出方式：$2"
        shift
        ;;
      --export-method=*)
        IOS_EXPORT_METHOD="$(normalize_ios_export_method "${1#*=}")" || die "未知 iOS 导出方式：${1#*=}"
        ;;
      --build-name)
        [[ $# -ge 2 ]] || die "--build-name 需要版本号，例如 1.0.0"
        BUILD_NAME="$2"
        shift
        ;;
      --build-name=*)
        BUILD_NAME="${1#*=}"
        ;;
      --build-number)
        [[ $# -ge 2 ]] || die "--build-number 需要构建号，例如 1"
        BUILD_NUMBER="$2"
        shift
        ;;
      --build-number=*)
        BUILD_NUMBER="${1#*=}"
        ;;
      --output-dir)
        [[ $# -ge 2 ]] || die "--output-dir 需要目录路径"
        OUTPUT_DIR="$2"
        shift
        ;;
      --output-dir=*)
        OUTPUT_DIR="${1#*=}"
        ;;
      --)
        shift
        positional+=("$@")
        break
        ;;
      -*)
        die "未知参数：$1（见 --help）"
        ;;
      *)
        positional+=("$1")
        ;;
    esac
    shift
  done

  if [[ ${#positional[@]} -ge 1 ]]; then
    PLATFORM="$(normalize_platform "${positional[0]}")" || die "未知平台：${positional[0]}"
  fi
  if [[ ${#positional[@]} -ge 2 ]]; then
    FORMAT="${positional[1]}"
  fi
  if [[ ${#positional[@]} -ge 3 ]]; then
    die "多余参数：${positional[*]:2}"
  fi
}

ensure_single_platform_format() {
  local platform="$1"
  local format_var="$2"
  local current="${!format_var}"

  if [[ -n "$current" ]]; then
    current="$(normalize_format "$platform" "$current")" \
      || die "平台 ${platform} 不支持格式：${current}"
    printf -v "$format_var" '%s' "$current"
    return 0
  fi

  local opts
  # shellcheck disable=SC2206
  opts=($(formats_for_platform "$platform"))
  if [[ ${#opts[@]} -eq 1 ]]; then
    printf -v "$format_var" '%s' "${opts[0]}"
    echo ""
    echo "==> ${platform} 产物格式：${!format_var}"
    return 0
  fi

  case "$platform" in
    macos) prompt_choice "选择 macOS 产物格式" "$format_var" "${opts[@]}" ;;
    windows) prompt_choice "选择 Windows 产物格式" "$format_var" "${opts[@]}" ;;
    android) prompt_choice "选择 Android 产物格式" "$format_var" "${opts[@]}" ;;
    ios) prompt_choice "选择 iOS 产物格式" "$format_var" "${opts[@]}" ;;
  esac
}

ensure_ios_export_method() {
  if [[ -z "$IOS_EXPORT_METHOD" ]]; then
    prompt_choice "选择 iOS 导出方式（签名 / 分发）" IOS_EXPORT_METHOD \
      "ad-hoc" "app-store" "development" "enterprise"
  else
    IOS_EXPORT_METHOD="$(normalize_ios_export_method "$IOS_EXPORT_METHOD")" \
      || die "未知 iOS 导出方式：${IOS_EXPORT_METHOD}"
  fi
}

ensure_platform_format() {
  if [[ -z "$PLATFORM" ]]; then
    prompt_choice "选择打包平台" PLATFORM "macos" "windows" "android" "ios" "all"
  fi

  if [[ "$PLATFORM" == "all" ]]; then
    if [[ -n "$FORMAT" ]]; then
      die "平台 all 不支持指定单一格式（请去掉 format，或改选具体平台）"
    fi
    return 0
  fi

  ensure_single_platform_format "$PLATFORM" FORMAT

  if [[ "$PLATFORM" == "ios" ]]; then
    ensure_ios_export_method
  fi
}

pack_one_platform() {
  local platform="$1"
  local format="$2"
  PLATFORM="$platform"
  FORMAT="$format"

  echo ""
  if [[ "$platform" == "ios" ]]; then
    echo "==> 将打包：platform=${platform}  format=${format}  export=${IOS_EXPORT_METHOD}  display=$(app_display_name)"
  else
    echo "==> 将打包：platform=${platform}  format=${format}  display=$(app_display_name)"
  fi

  case "$platform" in
    macos) pack_macos ;;
    windows) pack_windows ;;
    android) pack_android ;;
    ios) pack_ios ;;
    *) die "未知平台：${platform}" ;;
  esac
}

pack_all_platforms() {
  local host_os
  host_os="$(detect_host_os)"
  local -a targets
  # shellcheck disable=SC2206
  targets=($(platforms_for_host)) || die "当前主机（${host_os}）无可打包平台"

  echo ""
  echo "==> 所有平台：主机=${host_os}，将依次打包：${targets[*]}"

  local want_open="$OPEN_OUT"
  OPEN_OUT=0

  local platform format
  local -a done_list=()
  for platform in "${targets[@]}"; do
    format="$(default_format_for_platform "$platform")"
    if [[ "$platform" == "ios" ]]; then
      ensure_ios_export_method
    fi
    echo ""
    echo "========== [${platform} / ${format}] =========="
    pack_one_platform "$platform" "$format"
    done_list+=("${platform}:${format}")
  done

  OPEN_OUT="$want_open"
  echo ""
  echo "==> 全部打包完成：${done_list[*]}"
  if [[ "$OPEN_OUT" == "1" ]]; then
    open_output_dir "${ROOT_DIR}/dist"
  fi
}

# ── macOS ────────────────────────────────────────────────────────────────────

pack_macos_pkg_from_app() {
  local app_path="$1"
  local out_pkg="$2"
  need_cmd pkgbuild
  [[ -d "$app_path" ]] || die "未找到 .app：${app_path}"

  local stage
  stage="$(mktemp -d "${TMPDIR:-/tmp}/${APP_NAME}-pkg.XXXXXX")"
  cp -R "$app_path" "${stage}/${APP_NAME}.app"

  echo "==> 生成 PKG → ${out_pkg}"
  # 安装到 /Applications；用户安装时可能需要管理员权限。
  pkgbuild \
    --root "$stage" \
    --install-location /Applications \
    --identifier "${BUNDLE_ID}.pkg" \
    --version "${BUILD_NAME}" \
    "$out_pkg"

  rm -rf "$stage"
}

pack_macos() {
  [[ "$(detect_host_os)" == "macos" ]] || die "macOS 打包只能在 macOS 上执行"
  require_flutter
  resolve_version
  use_pack_channel

  local out_dir="${OUTPUT_DIR:-$(default_output_dir macos)}"
  local stamp
  stamp="$(stamp_now)"
  local macos_script="${ROOT_DIR}/scripts/build_macos.sh"
  [[ -x "$macos_script" || -f "$macos_script" ]] || die "缺少 ${macos_script}"
  local display_name
  display_name="$(app_display_name)"

  echo "==> DeepSeekChat macOS 打包（${FORMAT}）"
  echo "    version: ${BUILD_NAME}+${BUILD_NUMBER}"
  echo "    display: ${display_name}"
  echo "    output:  ${out_dir}"

  local -a build_args=(
    --build-name "$BUILD_NAME"
    --build-number "$BUILD_NUMBER"
    --output-dir "$out_dir"
  )
  if [[ "${SKIP_PUB_GET:-0}" == "1" ]]; then
    export SKIP_PUB_GET=1
  fi

  case "$FORMAT" in
    app)
      bash "$macos_script" --app-only "${build_args[@]}"
      ;;
    dmg)
      bash "$macos_script" "${build_args[@]}"
      ;;
    pkg)
      bash "$macos_script" --app-only "${build_args[@]}"
      local out_app="${out_dir}/${APP_NAME}.app"
      local out_pkg="${out_dir}/${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}.pkg"
      pack_macos_pkg_from_app "$out_app" "$out_pkg"
      echo ""
      echo "==> PKG 打包完成"
      echo "    .app: ${out_app}"
      echo "    .pkg: ${out_pkg}"
      ;;
  esac

  open_output_dir "$out_dir"
}

# ── Windows ──────────────────────────────────────────────────────────────────

find_inno_iscc() {
  if [[ -n "${INNO_SETUP_ISCC:-}" && -f "${INNO_SETUP_ISCC}" ]]; then
    echo "$INNO_SETUP_ISCC"
    return 0
  fi
  if command -v iscc >/dev/null 2>&1; then
    command -v iscc
    return 0
  fi
  if command -v ISCC.exe >/dev/null 2>&1; then
    command -v ISCC.exe
    return 0
  fi

  local candidates=(
    "/c/Program Files (x86)/Inno Setup 6/ISCC.exe"
    "/c/Program Files/Inno Setup 6/ISCC.exe"
    "/c/Program Files (x86)/Inno Setup 5/ISCC.exe"
    "/c/Program Files/Inno Setup 5/ISCC.exe"
  )
  local p
  for p in "${candidates[@]}"; do
    if [[ -f "$p" ]]; then
      echo "$p"
      return 0
    fi
  done

  if command -v where.exe >/dev/null 2>&1; then
    local found
    found="$(where.exe ISCC.exe 2>/dev/null | head -n1 | tr -d '\r')"
    if [[ -n "$found" ]]; then
      to_unix_path "$found"
      return 0
    fi
  fi
  return 1
}

write_inno_iss() {
  local iss_path="$1"
  local source_dir_win="$2"
  local out_dir_win="$3"
  local out_base="$4"
  local display_name="${5:-$(app_display_name)}"

  cat >"$iss_path" <<EOF
; Generated by scripts/build-devices.sh — do not edit by hand unless needed.
#define MyAppName "${display_name}"
#define MyAppDirName "${APP_NAME}"
#define MyAppVersion "${BUILD_NAME}"
#define MyAppPublisher "DeepSeekChat"
#define MyAppExeName "${BINARY_NAME}.exe"
#define MyAppId "${BUNDLE_ID}"

[Setup]
AppId={{A7C3E9D1-2F4B-4C8A-9E1D-DeepSeekChat01}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\\{#MyAppDirName}
DefaultGroupName={#MyAppName}
OutputDir=${out_dir_win}
OutputBaseFilename=${out_base}
Compression=lzma
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\\{#MyAppExeName}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "${source_dir_win}\\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\\{#MyAppName}"; Filename: "{app}\\{#MyAppExeName}"
Name: "{autodesktop}\\{#MyAppName}"; Filename: "{app}\\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
EOF
}

win_path() {
  local p="$1"
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -w "$p"
  else
    # Git Bash: /c/foo → C:\foo
    if [[ "$p" =~ ^/([a-zA-Z])/(.*)$ ]]; then
      echo "${BASH_REMATCH[1]^}:\\${BASH_REMATCH[2]//\//\\}"
    else
      echo "$p"
    fi
  fi
}

make_windows_zip() {
  local src_dir="$1"
  local zip_path="$2"
  rm -f "$zip_path"
  if command -v powershell.exe >/dev/null 2>&1; then
    local src_win zip_win
    src_win="$(win_path "$src_dir")"
    zip_win="$(win_path "$zip_path")"
    powershell.exe -NoProfile -Command \
      "Compress-Archive -Path (Join-Path '${src_win}' '*') -DestinationPath '${zip_win}' -Force" \
      || die "Compress-Archive 失败"
  elif command -v zip >/dev/null 2>&1; then
    (
      cd "$src_dir"
      zip -r "$zip_path" .
    ) || die "zip 失败"
  else
    die "需要 powershell.exe 或 zip 才能生成 Windows zip 包"
  fi
}

# Temporarily set Windows window title in main.cpp for the current channel.
with_windows_native_display_name() {
  local display_name="$1"
  shift
  local main_cpp="${ROOT_DIR}/windows/runner/main.cpp"
  local bak="${main_cpp}.channel.bak"
  local status=0
  cp "$main_cpp" "$bak"
  if [[ "$display_name" == "$APP_NAME" ]]; then
    sed 's/L"DeepSeekChat（开发版）"/L"DeepSeekChat"/g' "$bak" >"$main_cpp"
  fi
  "$@" || status=$?
  mv -f "$bak" "$main_cpp"
  return "$status"
}

pack_windows() {
  [[ "$(detect_host_os)" == "windows" ]] || die "Windows 打包只能在 Windows（Git Bash / MSYS）上执行"
  require_flutter
  resolve_version
  use_pack_channel
  maybe_pub_get

  local out_dir="${OUTPUT_DIR:-$(default_output_dir windows)}"
  local stamp
  stamp="$(stamp_now)"
  local release_dir="${ROOT_DIR}/build/windows/x64/runner/Release"
  local display_name channel_define
  display_name="$(app_display_name)"
  channel_define="$(flutter_app_channel_define)"
  mkdir -p "$out_dir"

  echo "==> DeepSeekChat Windows 打包（${FORMAT}）"
  echo "    version: ${BUILD_NAME}+${BUILD_NUMBER}"
  echo "    display: ${display_name}"
  echo "    output:  ${out_dir}"

  echo "==> flutter build windows --release"
  with_windows_native_display_name "$display_name" \
    flutter build windows --release \
      --build-name="$BUILD_NAME" \
      --build-number="$BUILD_NUMBER" \
      "$channel_define"

  [[ -d "$release_dir" ]] || die "未找到产物：${release_dir}"
  [[ -f "${release_dir}/${BINARY_NAME}.exe" ]] || die "未找到 ${BINARY_NAME}.exe"

  case "$FORMAT" in
    zip)
      local out_zip="${out_dir}/${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}-windows.zip"
      echo "==> 生成 ZIP → ${out_zip}"
      make_windows_zip "$release_dir" "$out_zip"
      echo ""
      echo "==> 打包完成"
      echo "    display: ${display_name}"
      echo "    .zip: ${out_zip}"
      ;;
    exe)
      local iscc
      iscc="$(find_inno_iscc)" || die "未找到 Inno Setup 编译器 ISCC.exe。请安装 Inno Setup 6，或设置 INNO_SETUP_ISCC=/path/to/ISCC.exe"
      local stage="${out_dir}/_installer_stage"
      local iss="${out_dir}/${APP_NAME}.iss"
      local out_base="${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}-Setup"
      rm -rf "$stage"
      mkdir -p "$stage"
      cp -R "${release_dir}/." "$stage/"

      local stage_win out_win
      stage_win="$(win_path "$stage")"
      out_win="$(win_path "$out_dir")"
      write_inno_iss "$iss" "$stage_win" "$out_win" "$out_base" "$display_name"

      echo "==> 使用 Inno Setup 生成安装包…"
      "$iscc" "$(win_path "$iss")" || die "Inno Setup 编译失败"

      local out_exe="${out_dir}/${out_base}.exe"
      [[ -f "$out_exe" ]] || die "未找到安装包：${out_exe}"
      rm -rf "$stage"
      echo ""
      echo "==> 打包完成"
      echo "    display: ${display_name}"
      echo "    .exe: ${out_exe}"
      echo "    .iss: ${iss}"
      ;;
  esac

  open_output_dir "$out_dir"
}

# ── Android ──────────────────────────────────────────────────────────────────

pack_android() {
  require_flutter
  resolve_version
  use_pack_channel
  maybe_pub_get

  local out_dir="${OUTPUT_DIR:-$(default_output_dir android)}"
  local stamp
  stamp="$(stamp_now)"
  local display_name channel_define
  display_name="$(app_display_name)"
  channel_define="$(flutter_app_channel_define)"
  mkdir -p "$out_dir"

  echo "==> DeepSeekChat Android 打包（${FORMAT}）"
  echo "    version: ${BUILD_NAME}+${BUILD_NUMBER}"
  echo "    display: ${display_name}"
  echo "    appId:   ${ANDROID_APP_ID}"
  echo "    output:  ${out_dir}"

  case "$FORMAT" in
    apk)
      echo "==> flutter build apk --release"
      flutter build apk --release \
        --build-name="$BUILD_NAME" \
        --build-number="$BUILD_NUMBER" \
        "$channel_define"
      local src="${ROOT_DIR}/build/app/outputs/flutter-apk/app-release.apk"
      [[ -f "$src" ]] || die "未找到 APK：${src}"
      local dest="${out_dir}/${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}.apk"
      cp -f "$src" "$dest"
      echo ""
      echo "==> 打包完成"
      echo "    display: ${display_name}"
      echo "    .apk: ${dest}"
      ;;
    aab)
      echo "==> flutter build appbundle --release"
      flutter build appbundle --release \
        --build-name="$BUILD_NAME" \
        --build-number="$BUILD_NUMBER" \
        "$channel_define"
      local src="${ROOT_DIR}/build/app/outputs/bundle/release/app-release.aab"
      [[ -f "$src" ]] || die "未找到 AAB：${src}"
      local dest="${out_dir}/${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}.aab"
      cp -f "$src" "$dest"
      echo ""
      echo "==> 打包完成"
      echo "    display: ${display_name}"
      echo "    .aab: ${dest}"
      ;;
  esac

  open_output_dir "$out_dir"
}

# ── iOS ──────────────────────────────────────────────────────────────────────

with_ios_native_display_name() {
  local display_name="$1"
  shift
  local plist="${ROOT_DIR}/ios/Runner/Info.plist"
  local bak="${plist}.channel.bak"
  local status=0
  cp "$plist" "$bak"
  set_bundle_display_name "$plist" "$display_name" || true
  "$@" || status=$?
  mv -f "$bak" "$plist"
  return "$status"
}

pack_ios() {
  [[ "$(detect_host_os)" == "macos" ]] || die "iOS 打包只能在 macOS 上执行"
  require_flutter
  need_cmd xcodebuild
  resolve_version
  use_pack_channel
  maybe_pub_get

  local out_dir="${OUTPUT_DIR:-$(default_output_dir ios)}"
  local stamp
  stamp="$(stamp_now)"
  mkdir -p "$out_dir"

  local export_method="${IOS_EXPORT_METHOD:-ad-hoc}"
  local display_name channel_define
  display_name="$(app_display_name)"
  channel_define="$(flutter_app_channel_define)"

  echo "==> DeepSeekChat iOS 打包（ipa / ${export_method}）"
  echo "    version: ${BUILD_NAME}+${BUILD_NUMBER}"
  echo "    display: ${display_name}"
  echo "    bundle:  ${IOS_BUNDLE_ID}"
  echo "    output:  ${out_dir}"

  # 首次或 Pods 缺失时先装依赖（vendored SDWebImage / SwiftyGif）
  if [[ ! -d "${ROOT_DIR}/ios/Pods" || ! -f "${ROOT_DIR}/ios/Podfile.lock" ]]; then
    echo "==> ios/Pods 未就绪，运行 ios_pod_install.sh…"
    bash "${ROOT_DIR}/scripts/ios_pod_install.sh"
  fi

  echo "==> flutter build ipa --release --export-method=${export_method}"
  with_ios_native_display_name "$display_name" \
    flutter build ipa --release \
      --export-method="$export_method" \
      --build-name="$BUILD_NAME" \
      --build-number="$BUILD_NUMBER" \
      "$channel_define"

  local ipa_src=""
  local candidate
  # Flutter 通常输出到 build/ios/ipa/*.ipa
  shopt -s nullglob
  local ipas=("${ROOT_DIR}/build/ios/ipa/"*.ipa)
  shopt -u nullglob
  if [[ ${#ipas[@]} -gt 0 ]]; then
    ipa_src="$(ls -t "${ipas[@]}" | head -n1)"
  fi

  if [[ -z "$ipa_src" || ! -f "$ipa_src" ]]; then
    candidate="$(find "${ROOT_DIR}/build/ios" -type f -name '*.ipa' 2>/dev/null | head -n1 || true)"
    if [[ -n "$candidate" && -f "$candidate" ]]; then
      ipa_src="$candidate"
    fi
  fi

  [[ -n "$ipa_src" && -f "$ipa_src" ]] || die \
    "未找到 .ipa。请在 Xcode 中确认签名（Bundle ID=${IOS_BUNDLE_ID}，Automatic Signing），或检查 build/ios/archive/"

  local dest="${out_dir}/${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}-${export_method}.ipa"
  cp -f "$ipa_src" "$dest"

  echo ""
  echo "==> 打包完成"
  echo "    display: ${display_name}"
  echo "    .ipa: ${dest}"
  echo "    导出: ${export_method}"

  open_output_dir "$out_dir"
}

main() {
  parse_args "$@"
  use_pack_channel
  ensure_platform_format

  if [[ "$PLATFORM" == "all" ]]; then
    pack_all_platforms
    return 0
  fi

  pack_one_platform "$PLATFORM" "$FORMAT"
}

main "$@"
