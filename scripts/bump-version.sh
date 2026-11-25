#!/usr/bin/env bash
# 根据本地 git tag 提升发布版本号，并同步 pubspec.yaml。
#
# 规则：
#   - 只有执行本脚本（打 tag）后，版本号才会同步 / +1
#   - 打 tag 之后、下一次 bump 之前：各平台打包都读同一最新 tag → 算同一次版本
#   - 已有 tag 时默认 build +1（1.0.0+1 → 1.0.0+2）
#   - 尚无版本 tag 时：首次打 tag 同步当前 pubspec（不自动 +1）
#
# Usage:
#   ./scripts/bump-version.sh              # 有 tag 则 build +1；无 tag 则首次同步
#   ./scripts/bump-version.sh patch        # 1.0.0 → 1.0.1，build +1
#   ./scripts/bump-version.sh minor        # 1.0.0 → 1.1.0，build +1
#   ./scripts/bump-version.sh major        # 1.0.0 → 2.0.0，build +1
#   ./scripts/bump-version.sh --dry-run
#   ./scripts/bump-version.sh --set 1.2.0+9
#
# Env:
#   VERSION_TAG_PREFIX=v   tag 前缀（默认 v）

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=lib/version.sh
source "${ROOT_DIR}/scripts/lib/version.sh"

die() {
  echo "error: $*" >&2
  exit 1
}

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

need_git_repo() {
  git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || die "当前目录不是 git 仓库"
}

split_semver() {
  local name="$1"
  local major minor patch
  IFS='.' read -r major minor patch <<<"$name"
  [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ && "$patch" =~ ^[0-9]+$ ]] \
    || die "非法语义化版本：$name（需要 MAJOR.MINOR.PATCH）"
  echo "$major $minor $patch"
}

bump_name() {
  local name="$1"
  local kind="$2"
  local major minor patch
  read -r major minor patch < <(split_semver "$name")
  case "$kind" in
    build|"")
      echo "$name"
      ;;
    patch)
      echo "${major}.${minor}.$((patch + 1))"
      ;;
    minor)
      echo "${major}.$((minor + 1)).0"
      ;;
    major)
      echo "$((major + 1)).0.0"
      ;;
    *)
      die "未知 bump 类型：$kind（build|patch|minor|major）"
      ;;
  esac
}

DRY_RUN=0
BUMP_KIND="build"
SET_VERSION=""

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      --dry-run)
        DRY_RUN=1
        ;;
      --set)
        [[ $# -ge 2 ]] || die "--set 需要版本，例如 1.0.0+2"
        SET_VERSION="$2"
        shift
        ;;
      --set=*)
        SET_VERSION="${1#*=}"
        ;;
      build|patch|minor|major)
        BUMP_KIND="$1"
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
  need_git_repo

  local cur_tag cur_name cur_build
  local next_name next_build next_tag

  cur_tag="$(latest_version_tag || true)"
  if [[ -n "$cur_tag" ]]; then
    read -r cur_name cur_build < <(version_from_tag "$cur_tag")
  else
    read -r cur_name cur_build < <(read_pubspec_version)
    echo "==> 尚无本地版本 tag，以 pubspec 为起点：${cur_name}+${cur_build}"
  fi

  if [[ -n "$SET_VERSION" ]]; then
    [[ "$SET_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([+][0-9]+)?$ ]] \
      || die "--set 格式应为 MAJOR.MINOR.PATCH 或 MAJOR.MINOR.PATCH+BUILD"
    read -r next_name next_build < <(parse_flutter_version "$SET_VERSION")
  elif [[ -z "$cur_tag" && "$BUMP_KIND" == "build" ]]; then
    # 首次：只打与当前 pubspec 一致的 tag，不自动 +1
    next_name="$cur_name"
    next_build="$cur_build"
  else
    next_name="$(bump_name "$cur_name" "$BUMP_KIND")"
    next_build="$((cur_build + 1))"
  fi

  next_tag="$(format_version_tag "$next_name" "$next_build")"

  if git -C "$ROOT_DIR" rev-parse -q --verify "refs/tags/${next_tag}" >/dev/null 2>&1; then
    die "本地已存在 tag：${next_tag}"
  fi

  echo "==> 版本 bump"
  echo "    当前: ${cur_name}+${cur_build}${cur_tag:+ (tag ${cur_tag})}"
  echo "    下一: ${next_name}+${next_build} (tag ${next_tag})"

  if [[ "$DRY_RUN" == "1" ]]; then
    echo "==> dry-run，未写入 pubspec / 未打 tag"
    exit 0
  fi

  write_pubspec_version "$next_name" "$next_build"
  echo "==> 已更新 pubspec.yaml → version: ${next_name}+${next_build}"

  git -C "$ROOT_DIR" tag "$next_tag"
  echo "==> 已创建本地 tag：${next_tag}"
  echo "==> 之后各平台打包将统一使用 ${next_name}+${next_build}"
  echo "    （推送远程可选：git push origin ${next_tag}）"
}

main "$@"
