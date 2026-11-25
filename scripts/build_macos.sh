#!/usr/bin/env bash
# 一键打包 DeepSeekChat macOS 客户端（Release .app + DMG）。
#
# Usage:
#   ./scripts/build_macos.sh                 # 打包（显示名 DeepSeekChat）
#   ./scripts/build_macos.sh --app-only      # 只打 .app，不生成 DMG
#   ./scripts/build_macos.sh --open          # 打包完成后打开输出目录
#   ./scripts/build_macos.sh --build-name 1.2.0 --build-number 42
#   SKIP_PUB_GET=1 ./scripts/build_macos.sh
#
# Env:
#   SKIP_PUB_GET=1                 跳过 flutter pub get
#   OUTPUT_DIR=                    自定义输出目录（默认 dist/macos）
#   FORCE_MIME_GUESS_CRATES_IO=1   不走 GitHub：mime_guess 改用 crates.io（预编译会失效，本地编 Rust）
#   SKIP_PRECOMPILED_PREFETCH=1    跳过预编译二进制预拉（仅当你已有本地缓存时）
#   WIPE=1                         打包后强制清空本机全部本地数据
#   KEEP_DATA=1                    打包后完全不动本机本地数据
#   CLEAR_SESSIONS=1               更新打包时只清会话，仍保留登录 / API Key
#   INSTALL_APPS=1                 打包后覆盖更新 /Applications 中的 app（默认不安装）
#
# 显示名：
#   - 本脚本打包产物：DeepSeekChat
#   - 本地开发 / 测试（start-devices）：DeepSeekChat（开发版）
#
# 本机数据策略（打包成功后）：
#   - 每台机器第一次打包：清空全部本地数据（无登录 / 无 API Key / 无会话）
#   - 之后更新覆盖打包：保留登录信息与 DeepSeek API Key（默认不动本地数据）
#
# App 占用策略：
#   - 打包时若 app 仍在运行：提示一句并继续（不强制退出）
#   - INSTALL_APPS=1 且 app 仍在运行：弹框询问是否关闭；否 → 取消本次更新

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DeepSeekChat"
DEFAULT_OUTPUT_DIR="${ROOT_DIR}/dist/macos"
PRECOMPILED_CACHE_ROOT="${HOME}/.cache/deepseekclient/cargokit-precompiled"

# shellcheck source=lib/macos_app_data.sh
source "${ROOT_DIR}/scripts/lib/macos_app_data.sh"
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
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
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
# macOS 打包优先走 cargokit 预编译二进制（见仓库根 cargokit_options.yaml），
# 避免每次构建都 clone knopp/mime_guess（国内常 Empty reply / 极慢）。
#
# 注意：预编译二进制本身也在 GitHub Releases。Cargokit 用 Dart http 下载时
# 常 Operation timed out（大文件 + 代理）；本脚本用 curl 预拉并写入缓存，
# 让构建阶段跳过 Dart 下载。
#
# 源码回退时：mime_guess 只用于 linux/windows，把 git patch 改成 crates.io，
# 不依赖 GitHub（可用 rsproxy 等镜像）。
MIME_GUESS_GIT_URL="https://github.com/knopp/mime_guess.git"
MIME_GUESS_GIT_REV="8c9abd38a5845db2d8a91a02fee16b226c364874"
MIME_GUESS_CARGO_DB_NAME="mime_guess-1f9d469bd0f4ac58"
PRECOMPILED_URL_PREFIX="https://github.com/superlistapp/super_native_extensions/releases/download/precompiled_"
PRECOMPILED_LIB_NAME="libsuper_native_extensions.a"
PRECOMPILED_TARGETS=(
  "aarch64-apple-darwin"
  "x86_64-apple-darwin"
)

uses_precompiled_binaries() {
  local opts="${ROOT_DIR}/cargokit_options.yaml"
  [[ -f "$opts" ]] || return 1
  grep -Eq '^[[:space:]]*use_precompiled_binaries:[[:space:]]*true[[:space:]]*$' "$opts"
}

find_sne_rust_dir() {
  local cargo_toml
  cargo_toml="$(find "${HOME}/.pub-cache" -path '*/super_native_extensions-*/rust/Cargo.toml' 2>/dev/null | head -n1 || true)"
  if [[ -n "$cargo_toml" && -f "$cargo_toml" ]]; then
    dirname "$cargo_toml"
  fi
}

# 与 cargokit CrateHash 一致：对 src/**/*.rs + Cargo.toml/lock + build.rs + cargokit.yaml 按行哈希，取前 128bit hex。
compute_crate_hash() {
  local manifest_dir="$1"
  python3 - "$manifest_dir" <<'PY'
import hashlib, sys
from pathlib import Path
manifest = Path(sys.argv[1])
files = []
src = manifest / "src"
if src.is_dir():
    files.extend(sorted(p for p in src.rglob("*") if p.is_file()))
for name in ("Cargo.toml", "Cargo.lock", "build.rs", "cargokit.yaml"):
    p = manifest / name
    if p.exists():
        files.append(p)
h = hashlib.sha256()
for f in files:
    text = f.read_text(encoding="utf-8", errors="replace")
    for line in text.splitlines():
        h.update(line.encode("utf-8"))
print(h.hexdigest()[:32])
PY
}

precompiled_cache_complete() {
  local cache_dir="$1"
  local t
  [[ -d "$cache_dir" ]] || return 1
  for t in "${PRECOMPILED_TARGETS[@]}"; do
    [[ -f "${cache_dir}/${t}_${PRECOMPILED_LIB_NAME}" ]] || return 1
  done
  return 0
}

download_precompiled_binaries() {
  local crate_hash="$1"
  local cache_dir="${PRECOMPILED_CACHE_ROOT}/${crate_hash}"
  local base="${PRECOMPILED_URL_PREFIX}${crate_hash}"
  local t file url tmp
  mkdir -p "$cache_dir"
  need_cmd curl
  for t in "${PRECOMPILED_TARGETS[@]}"; do
    file="${t}_${PRECOMPILED_LIB_NAME}"
    if [[ -f "${cache_dir}/${file}" ]]; then
      echo "    已缓存: ${file}"
      continue
    fi
    url="${base}/${file}"
    tmp="${cache_dir}/${file}.partial"
    echo "    下载: ${file}"
    if ! curl -fL --retry 5 --retry-delay 2 --connect-timeout 20 --max-time 300 \
      -o "$tmp" "$url"; then
      rm -f "$tmp"
      return 1
    fi
    mv "$tmp" "${cache_dir}/${file}"
  done
  precompiled_cache_complete "$cache_dir"
}

seed_precompiled_into_xcode_temp() {
  local crate_hash="$1"
  local cache_dir="${PRECOMPILED_CACHE_ROOT}/${crate_hash}"
  local dest
  precompiled_cache_complete "$cache_dir" || return 1
  for dest in \
    "${ROOT_DIR}/build/macos/Build/Intermediates.noindex/Pods.build/Release/super_native_extensions.build/precompiled/${crate_hash}" \
    "${ROOT_DIR}/build/macos/Build/Intermediates.noindex/Pods.build/Debug/super_native_extensions.build/precompiled/${crate_hash}"
  do
    mkdir -p "$dest"
    cp -f "${cache_dir}/"*_libsuper_native_extensions.a "$dest/" 2>/dev/null || true
  done
}

# Xcode 脚本阶段可能清掉 TARGET_TEMP_DIR；在 build_pod.sh 里再种一次缓存。
install_build_pod_seed_hook() {
  local crate_hash="$1"
  local cache_dir="${PRECOMPILED_CACHE_ROOT}/${crate_hash}"
  local build_pod
  build_pod="$(find "${HOME}/.pub-cache" -path '*/super_native_extensions-*/cargokit/build_pod.sh' 2>/dev/null | head -n1 || true)"
  [[ -n "$build_pod" && -f "$build_pod" ]] || return 0
  python3 - "$build_pod" "$crate_hash" "$cache_dir" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
crate_hash = sys.argv[2]
cache_dir = sys.argv[3]
text = path.read_text()
lines = text.splitlines(keepends=True)
out, skip = [], False
for line in lines:
    if "# deepseekclient-precompiled-seed:" in line:
        skip = True
        continue
    if skip:
        if line.strip() == "fi":
            skip = False
        continue
    out.append(line)
text = "".join(out)
needle = 'sh "$BASEDIR/run_build_tool.sh" build-pod "$@"'
if needle not in text:
    sys.exit(0)
hook = (
    f'# deepseekclient-precompiled-seed:{crate_hash}\n'
    f'DEEPSEEK_CARGOKIT_PRECOMPILED_CACHE="{cache_dir}"\n'
    'if [ -d "$DEEPSEEK_CARGOKIT_PRECOMPILED_CACHE" ]; then\n'
    f'  _ds_dest="$CARGOKIT_TARGET_TEMP_DIR/precompiled/{crate_hash}"\n'
    '  mkdir -p "$_ds_dest"\n'
    '  cp -f "$DEEPSEEK_CARGOKIT_PRECOMPILED_CACHE"/*.a "$_ds_dest/" 2>/dev/null || true\n'
    'fi\n'
    + needle
)
path.write_text(text.replace(needle, hook, 1))
PY
  echo "    已注入 build_pod.sh 预编译缓存 hook"
}

_RESTORE_CARGOKIT_OPTIONS=0

restore_build_side_effects() {
  if [[ "${_RESTORE_CARGOKIT_OPTIONS}" == "1" && -f "${ROOT_DIR}/cargokit_options.yaml.deepseekbak" ]]; then
    mv -f "${ROOT_DIR}/cargokit_options.yaml.deepseekbak" "${ROOT_DIR}/cargokit_options.yaml"
    _RESTORE_CARGOKIT_OPTIONS=0
  fi
  if [[ -n "${GIT_CONFIG_GLOBAL:-}" && -f "${GIT_CONFIG_GLOBAL}" ]]; then
    rm -f "${GIT_CONFIG_GLOBAL}"
  fi
}

enable_local_rust_fallback() {
  echo "    回退：关闭预编译，mime_guess → crates.io（本地编 Rust）"
  if [[ -f "${ROOT_DIR}/cargokit_options.yaml" ]]; then
    if [[ ! -f "${ROOT_DIR}/cargokit_options.yaml.deepseekbak" ]]; then
      cp "${ROOT_DIR}/cargokit_options.yaml" "${ROOT_DIR}/cargokit_options.yaml.deepseekbak"
    fi
    cat >"${ROOT_DIR}/cargokit_options.yaml" <<'EOF'
# Temporary local-build fallback (restored after script exits).
use_precompiled_binaries: false
EOF
    _RESTORE_CARGOKIT_OPTIONS=1
  fi
  bypass_mime_guess_github_patch || true
}

prepare_precompiled_or_fallback() {
  if [[ "${FORCE_MIME_GUESS_CRATES_IO:-0}" == "1" ]]; then
    enable_local_rust_fallback
    return 0
  fi
  if ! uses_precompiled_binaries; then
    return 0
  fi
  if [[ "${SKIP_PRECOMPILED_PREFETCH:-0}" == "1" ]]; then
    echo "    SKIP_PRECOMPILED_PREFETCH=1，跳过预拉"
    return 0
  fi

  local rust_dir crate_hash
  rust_dir="$(find_sne_rust_dir)"
  if [[ -z "$rust_dir" || ! -d "$rust_dir" ]]; then
    echo "    未找到 super_native_extensions rust 目录，稍后 pub get 再试"
    return 0
  fi
  crate_hash="$(compute_crate_hash "$rust_dir")"
  if [[ ! "$crate_hash" =~ ^[0-9a-f]{32}$ ]]; then
    echo "    无法计算 crate hash，改走本地 Rust 编译"
    enable_local_rust_fallback
    return 0
  fi
  echo "    crate hash: ${crate_hash}"

  if precompiled_cache_complete "${PRECOMPILED_CACHE_ROOT}/${crate_hash}"; then
    echo "    预编译缓存命中 → ${PRECOMPILED_CACHE_ROOT}/${crate_hash}"
  else
    echo "    用 curl 预拉 GitHub Releases 预编译库（避开 Dart http 超时）…"
    if ! download_precompiled_binaries "$crate_hash"; then
      echo "    预拉失败，改走本地 Rust 编译"
      enable_local_rust_fallback
      return 0
    fi
  fi
  seed_precompiled_into_xcode_temp "$crate_hash" || true
  install_build_pod_seed_hook "$crate_hash" || true
}

mime_guess_cache_ok() {
  local db_dir="${HOME}/.cargo/git/db/${MIME_GUESS_CARGO_DB_NAME}"
  [[ -d "$db_dir" ]] || return 1
  git -C "$db_dir" cat-file -t "$MIME_GUESS_GIT_REV" >/dev/null 2>&1
}

clear_broken_mime_guess_cache() {
  local path
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    if [[ -d "$path" ]] && git -C "$path" cat-file -t "$MIME_GUESS_GIT_REV" >/dev/null 2>&1; then
      continue
    fi
    echo "    清除损坏缓存: $path"
    rm -rf "$path"
  done < <(find "${HOME}/.cargo/git" -maxdepth 2 -type d -name 'mime_guess-*' 2>/dev/null || true)
}

prepare_rust_git_fetch() {
  echo "==> 配置 Cargo / Cargokit…"
  export CARGO_NET_GIT_FETCH_WITH_CLI=true
  # 让偶发 GitHub 访问尽快失败，避免卡数分钟
  export GIT_HTTP_LOW_SPEED_LIMIT=1000
  export GIT_HTTP_LOW_SPEED_TIME=15

  local tmp_gitconfig
  tmp_gitconfig="$(mktemp "${TMPDIR:-/tmp}/gitconfig.XXXXXX")"
  cat >"$tmp_gitconfig" <<'EOF'
[http]
	version = HTTP/1.1
	postBuffer = 524288000
[http "https://github.com"]
	version = HTTP/1.1
EOF
  export GIT_CONFIG_GLOBAL="$tmp_gitconfig"
  trap restore_build_side_effects EXIT

  # 只清损坏缓存；完好缓存一律保留（绝不先删再慢速重拉）
  if [[ -d "${HOME}/.cargo/git" ]]; then
    clear_broken_mime_guess_cache
  fi

  if uses_precompiled_binaries && [[ "${FORCE_MIME_GUESS_CRATES_IO:-0}" != "1" ]]; then
    echo "    use_precompiled_binaries=true → pub get 后用 curl 预拉 Releases（避开 Dart 超时）"
  elif mime_guess_cache_ok && [[ "${FORCE_MIME_GUESS_CRATES_IO:-0}" != "1" ]]; then
    echo "    mime_guess 本地缓存可用 → 跳过 GitHub 预拉"
  else
    echo "    将在 pub get 后把 mime_guess 改为 crates.io（不 clone GitHub）"
  fi

  need_cmd rustup
  need_cmd cargo
  rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null
}

# macOS 不链接 mime_guess；去掉 git patch 后走 crates.io，构建不再依赖 GitHub。
# 注意：改 Cargo.toml/lock 会使 precompiled crate-hash 对不上，因此仅作源码回退路径。
bypass_mime_guess_github_patch() {
  local cargo_toml cargo_lock
  cargo_toml="$(find "${HOME}/.pub-cache" -path '*/super_native_extensions-*/rust/Cargo.toml' 2>/dev/null | head -n1 || true)"
  if [[ -z "$cargo_toml" || ! -f "$cargo_toml" ]]; then
    echo "    未找到 super_native_extensions Cargo.toml（将在 pub get 后再试）"
    return 1
  fi
  cargo_lock="$(dirname "$cargo_toml")/Cargo.lock"
  if grep -q 'knopp/mime_guess' "$cargo_toml" 2>/dev/null; then
    echo "    改写: $cargo_toml （去掉 mime_guess git patch）"
    # 删除 [patch.crates-io] 整段（当前仅含 mime_guess）
    awk '
      BEGIN { skip=0 }
      /^\[patch\.crates-io\]/ { skip=1; next }
      /^\[/ { skip=0 }
      skip { next }
      { print }
    ' "$cargo_toml" >"${cargo_toml}.tmp" && mv "${cargo_toml}.tmp" "$cargo_toml"
  fi
  if [[ -f "$cargo_lock" ]] && grep -q 'knopp/mime_guess' "$cargo_lock" 2>/dev/null; then
    echo "    改写: $cargo_lock （mime_guess → crates.io）"
    # 让后续 cargo 按 registry 重新解析；删掉 git 源的 package 块
    awk '
      BEGIN { skip=0 }
      /^\[\[package\]\]/ {
        buf=$0 ORS
        capturing=1
        skip=0
        next
      }
      capturing {
        buf=buf $0 ORS
        if ($0 ~ /knopp\/mime_guess/) skip=1
        if ($0 ~ /^$/ || EOF) {
          if (!skip) printf "%s", buf
          capturing=0
          buf=""
          skip=0
        }
        next
      }
      { print }
    ' "$cargo_lock" >"${cargo_lock}.tmp" && mv "${cargo_lock}.tmp" "$cargo_lock"
  fi
  return 0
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
  # 打包 = 上线显示名 DeepSeekChat（无需 --prod）
  use_pack_channel
  local display_name
  display_name="$(app_display_name)"
  local channel_define
  channel_define="$(flutter_app_channel_define)"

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
  echo "    display: ${display_name}"
  echo "    output:  ${OUTPUT_DIR}"

  if [[ "${SKIP_PUB_GET:-0}" != "1" ]]; then
    echo "==> flutter pub get"
    flutter pub get
  else
    echo "==> SKIP_PUB_GET=1，跳过 flutter pub get"
  fi

  # pub get 之后：预拉预编译二进制（curl），失败则回退 crates.io 本地编译
  echo "==> 准备 super_native_extensions 原生库…"
  prepare_precompiled_or_fallback
  if [[ "${FORCE_MIME_GUESS_CRATES_IO:-0}" == "1" ]] || { ! uses_precompiled_binaries && ! mime_guess_cache_ok; }; then
    bypass_mime_guess_github_patch || true
  fi

  echo "==> flutter build macos --release"
  flutter build macos --release \
    --build-name="$BUILD_NAME" \
    --build-number="$BUILD_NUMBER" \
    "$channel_define"

  [[ -d "$app_src" ]] || die "未找到产物：${app_src}"

  # Dock / Finder 显示名：DeepSeekChat（包名仍为 DeepSeekChat.app）
  set_macos_app_display_name "$app_src" "$display_name" || true

  warn_if_macos_app_running_during_pack

  mkdir -p "$OUTPUT_DIR"
  local pack_app="$app_src"
  echo "==> 复制 .app → ${out_app}"
  # 若旧产物被占用导致覆盖失败：提示并忽略，后续用构建产物继续
  if [[ -e "$out_app" ]]; then
    if command -v xattr >/dev/null 2>&1; then
      xattr -cr "$out_app" 2>/dev/null || true
    fi
    if ! rm -rf "$out_app" 2>/dev/null; then
      echo "==> 提示：无法覆盖占用中的 ${out_app}，已忽略，改用构建产物继续。"
    fi
  fi
  if [[ ! -e "$out_app" ]]; then
    if cp -R "$app_src" "$out_app" 2>/dev/null; then
      pack_app="$out_app"
    else
      echo "==> 提示：复制到 ${out_app} 失败（可能因应用占用），已忽略，改用构建产物继续。"
      pack_app="$app_src"
    fi
  else
    # 仍在占用，未能删除旧产物
    pack_app="$app_src"
  fi

  if [[ "$APP_ONLY" -eq 0 ]]; then
    echo "==> 生成 DMG → ${out_dmg}"
    local stage
    stage="$(mktemp -d "${TMPDIR:-/tmp}/${APP_NAME}-dmg.XXXXXX")"
    cp -R "$pack_app" "${stage}/${APP_NAME}.app"
    ln -s /Applications "${stage}/Applications"
    hdiutil create \
      -volname "$display_name" \
      -srcfolder "$stage" \
      -ov \
      -format UDZO \
      "$out_dmg" >/dev/null
    rm -rf "$stage"
  fi

  echo ""
  echo "==> 打包完成"
  echo "    display: ${display_name}"
  if [[ -d "$out_app" ]]; then
    echo "    .app: ${out_app}"
  else
    echo "    .app: ${app_src}（dist 未覆盖成功）"
  fi
  if [[ "$APP_ONLY" -eq 0 ]]; then
    echo "    .dmg: ${out_dmg}"
  fi

  echo ""
  apply_macos_pack_data_policy

  if [[ "${INSTALL_APPS:-0}" == "1" ]]; then
    echo ""
    install_macos_app_to_applications "$pack_app"
  fi

  if [[ "$OPEN_OUT" -eq 1 ]]; then
    open "$OUTPUT_DIR"
  fi
}

main "$@"
