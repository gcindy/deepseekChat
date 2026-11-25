# Shared release version helpers.
#
# Source of truth for pack builds: the latest *local* git tag matching
#   vMAJOR.MINOR.PATCH
#   vMAJOR.MINOR.PATCH+BUILD
#
# Rules:
#   - Creating a local tag updates the release version (see scripts/bump-version.sh).
#   - Until the next tag, every platform pack uses the same BUILD_NAME+BUILD_NUMBER.
#   - Explicit --build-name / --build-number (or env) still wins.

VERSION_TAG_PREFIX="${VERSION_TAG_PREFIX:-v}"

# Returns "NAME BUILD" from a Flutter-style version string (e.g. 1.0.0+3).
parse_flutter_version() {
  local line="$1"
  local name build
  name="${line%%+*}"
  build="${line##*+}"
  if [[ "$name" == "$line" || -z "$build" ]]; then
    build="1"
  fi
  echo "${name} ${build}"
}

read_pubspec_version() {
  local line
  line="$(grep -E '^version:' "${ROOT_DIR}/pubspec.yaml" | head -n1 | awk '{print $2}')"
  [[ -n "$line" ]] || die "无法从 pubspec.yaml 读取 version"
  parse_flutter_version "$line"
}

# Strip optional leading "v" / "V".
strip_version_tag_prefix() {
  local tag="$1"
  echo "${tag#"${VERSION_TAG_PREFIX}"}" | sed 's/^[Vv]//'
}

# True if tag looks like v1.2.3 or v1.2.3+9 (optional v).
# Use [+] for a literal plus — macOS bash 3.2 ERE rejects \+.
is_version_tag() {
  local raw stripped
  raw="$1"
  stripped="$(strip_version_tag_prefix "$raw")"
  [[ "$stripped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([+][0-9]+)?$ ]]
}

# List local version tags, newest first (version sort).
list_version_tags() {
  local tag
  # Prefer version sort so v1.0.10 > v1.0.9; fall back to creatordate.
  while IFS= read -r tag; do
    [[ -n "$tag" ]] || continue
    if is_version_tag "$tag"; then
      echo "$tag"
    fi
  done < <(git -C "$ROOT_DIR" tag -l "${VERSION_TAG_PREFIX}*" --sort=-v:refname 2>/dev/null)
}

latest_version_tag() {
  list_version_tags | head -n1
}

# Count local version tags (used as monotonic BUILD_NUMBER when tag has no +N).
count_version_tags() {
  list_version_tags | wc -l | tr -d ' '
}

# Parse a tag into "NAME BUILD".
#   v1.0.0+12 → 1.0.0 12
#   v1.0.0    → 1.0.0 <tag-count>
version_from_tag() {
  local tag="$1"
  local stripped name build count
  stripped="$(strip_version_tag_prefix "$tag")"
  name="${stripped%%+*}"
  if [[ "$name" == "$stripped" ]]; then
    count="$(count_version_tags)"
    [[ "$count" =~ ^[1-9][0-9]*$ ]] || count="1"
    build="$count"
  else
    build="${stripped##*+}"
  fi
  echo "${name} ${build}"
}

# Resolve BUILD_NAME / BUILD_NUMBER for packaging.
# Priority: CLI/env already set → latest local version tag → pubspec.yaml.
resolve_version() {
  local tag pub_name pub_build tag_name tag_build

  if [[ -n "${BUILD_NAME:-}" && -n "${BUILD_NUMBER:-}" ]]; then
    return 0
  fi

  tag="$(latest_version_tag || true)"
  if [[ -n "$tag" ]]; then
    read -r tag_name tag_build < <(version_from_tag "$tag")
    BUILD_NAME="${BUILD_NAME:-$tag_name}"
    BUILD_NUMBER="${BUILD_NUMBER:-$tag_build}"
    VERSION_SOURCE="tag:${tag}"
    return 0
  fi

  read -r pub_name pub_build < <(read_pubspec_version)
  BUILD_NAME="${BUILD_NAME:-$pub_name}"
  BUILD_NUMBER="${BUILD_NUMBER:-$pub_build}"
  VERSION_SOURCE="pubspec"
}

write_pubspec_version() {
  local name="$1"
  local build="$2"
  local file="${ROOT_DIR}/pubspec.yaml"
  local tmp
  tmp="$(mktemp)"
  awk -v ver="${name}+${build}" '
    BEGIN { done = 0 }
    /^version:/ {
      if (!done) {
        print "version: " ver
        done = 1
        next
      }
    }
    { print }
  ' "$file" >"$tmp" && mv "$tmp" "$file"
}

format_version_tag() {
  local name="$1"
  local build="$2"
  echo "${VERSION_TAG_PREFIX}${name}+${build}"
}
