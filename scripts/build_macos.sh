#!/usr/bin/env bash
# 一键打包 DeepSeekChat macOS 客户端（Release .app + DMG）。
#
# Usage:
#   ./scripts/build_macos.sh                 # 打包 .app 并生成 DMG
#   ./scripts/build_macos.sh --app-only      # 只打 .app，不生成 DMG
#   ./scripts/build_macos.sh --open          # 打包完成后打开输出目录
#   ./scripts/build_macos.sh --build-name 1.2.0 --build-number 42
#   SKIP_PUB_GET=1 ./scripts/build_macos.sh
#
# Env:
#   SKIP_PUB_GET=1       跳过 flutter pub get
#   OUTPUT_DIR=          自定义输出目录（默认 dist/macos）

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DeepSeekChat"
DEFAULT_OUTPUT_DIR="${ROOT_DIR}/dist/macos"

die() {
  echo "error: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "找不到命令：$1（请先安装并加入 PATH）"
}

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
}

ensure_flutter_in_path() {
  if command -v flutter >/dev/null 2>&1; then
    return 0
  fi

  local candidates=(
    "${HOME}/flutter/bin"
    "${HOME}/develop/flutter/bin"
    "${HOME}/fvm/default/bin"
  )
  local dir
  for dir in "${candidates[@]}"; do
    if [[ -x "${dir}/flutter" ]]; then
      export PATH="${dir}:${PATH}"
      echo "==> Loaded Flutter from ${dir}"
      return 0
    fi
  done
  return 1
}

require_flutter() {
  ensure_flutter_in_path || die "找不到 flutter（请先安装 Flutter 并加入 PATH）"
}

# super_clipboard → super_native_extensions 会用 Cargo 拉 GitHub 依赖。
# 若全局配置了 url.git@github.com:.insteadOf https://github.com/，
# Cargo 内置 SSH 客户端常鉴权失败。构建期间强制走 git CLI + 纯 HTTPS。
prepare_rust_git_fetch() {
  echo "==> 配置 Cargo Git 拉取（HTTPS + git CLI）…"
  export CARGO_NET_GIT_FETCH_WITH_CLI=true

  # 不改用户 ~/.gitconfig：用空的进程级 global，绕开 insteadOf HTTPS→SSH
  local tmp_gitconfig
  tmp_gitconfig="$(mktemp "${TMPDIR:-/tmp}/gitconfig.XXXXXX")"
  : >"$tmp_gitconfig"
  export GIT_CONFIG_GLOBAL="$tmp_gitconfig"
  # shellcheck disable=SC2064
  trap "rm -f '$tmp_gitconfig'" EXIT

  # 清掉上次半拉失败的 mime_guess 缓存，避免 revision not found 假阳性
  if [[ -d "${HOME}/.cargo/git" ]]; then
    local path
    while IFS= read -r path; do
      [[ -n "$path" ]] || continue
      echo "    清除损坏缓存: $path"
      rm -rf "$path"
    done < <(find "${HOME}/.cargo/git" -maxdepth 2 -type d -name 'mime_guess-*' 2>/dev/null || true)
  fi

  need_cmd rustup
  need_cmd cargo
  # macOS universal（arm64 + x86_64）Release 需要这两个 target
  rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null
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

APP_ONLY=0
OPEN_OUT=0
BUILD_NAME=""
BUILD_NUMBER=""
OUTPUT_DIR="${OUTPUT_DIR:-$DEFAULT_OUTPUT_DIR}"

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      --app-only)
        APP_ONLY=1
        ;;
      --open)
        OPEN_OUT=1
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
      *)
        die "未知参数：$1（见 --help）"
        ;;
    esac
    shift
  done
}

main() {
  parse_args "$@"

  [[ "$(uname -s)" == "Darwin" ]] || die "只能在 macOS 上打包 macOS 客户端"
  require_flutter
  need_cmd hdiutil
  prepare_rust_git_fetch
  cd "$ROOT_DIR"

  local pub_name pub_build
  read -r pub_name pub_build < <(read_pubspec_version)
  BUILD_NAME="${BUILD_NAME:-$pub_name}"
  BUILD_NUMBER="${BUILD_NUMBER:-$pub_build}"

  local app_src="${ROOT_DIR}/build/macos/Build/Products/Release/${APP_NAME}.app"
  local stamp
  stamp="$(date +%Y%m%d-%H%M%S)"
  local out_app="${OUTPUT_DIR}/${APP_NAME}.app"
  local out_dmg="${OUTPUT_DIR}/${APP_NAME}-${BUILD_NAME}+${BUILD_NUMBER}-${stamp}.dmg"

  echo "==> DeepSeekChat macOS 打包"
  echo "    version: ${BUILD_NAME}+${BUILD_NUMBER}"
  echo "    output:  ${OUTPUT_DIR}"

  if [[ "${SKIP_PUB_GET:-0}" != "1" ]]; then
    echo "==> flutter pub get"
    flutter pub get
  else
    echo "==> SKIP_PUB_GET=1，跳过 flutter pub get"
  fi

  echo "==> flutter build macos --release"
  flutter build macos --release \
    --build-name="$BUILD_NAME" \
    --build-number="$BUILD_NUMBER"

  [[ -d "$app_src" ]] || die "未找到产物：${app_src}"

  mkdir -p "$OUTPUT_DIR"
  rm -rf "$out_app"
  echo "==> 复制 .app → ${out_app}"
  cp -R "$app_src" "$out_app"

  if [[ "$APP_ONLY" -eq 0 ]]; then
    echo "==> 生成 DMG → ${out_dmg}"
    local stage
    stage="$(mktemp -d "${TMPDIR:-/tmp}/${APP_NAME}-dmg.XXXXXX")"
    cp -R "$out_app" "${stage}/${APP_NAME}.app"
    ln -s /Applications "${stage}/Applications"
    hdiutil create \
      -volname "$APP_NAME" \
      -srcfolder "$stage" \
      -ov \
      -format UDZO \
      "$out_dmg" >/dev/null
    rm -rf "$stage"
  fi

  echo ""
  echo "==> 打包完成"
  echo "    .app: ${out_app}"
  if [[ "$APP_ONLY" -eq 0 ]]; then
    echo "    .dmg: ${out_dmg}"
  fi

  if [[ "$OPEN_OUT" -eq 1 ]]; then
    open "$OUTPUT_DIR"
  fi
}

main "$@"
