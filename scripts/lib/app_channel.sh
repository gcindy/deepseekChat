# Shared app display-name / channel helpers.
#   开发 / 测试（flutter run / start-devices）→ DeepSeekChat（开发版）
#   打包（build_macos / build-devices）      → DeepSeekChat
#
# Env (optional override):
#   APP_CHANNEL=dev|prod

APP_BASE_NAME="${APP_BASE_NAME:-DeepSeekChat}"
APP_CHANNEL="${APP_CHANNEL:-}"

resolve_app_channel() {
  if [[ -z "${APP_CHANNEL}" ]]; then
    APP_CHANNEL="dev"
  fi
  case "$APP_CHANNEL" in
    prod|production|release|ship)
      APP_CHANNEL="prod"
      ;;
    *)
      APP_CHANNEL="dev"
      ;;
  esac
}

# Pack scripts call this: shipping display name, no --prod flag needed.
use_pack_channel() {
  APP_CHANNEL="prod"
  resolve_app_channel
}

app_display_name() {
  resolve_app_channel
  if [[ "$APP_CHANNEL" == "prod" ]]; then
    echo "$APP_BASE_NAME"
  else
    echo "${APP_BASE_NAME}（开发版）"
  fi
}

flutter_app_channel_define() {
  resolve_app_channel
  echo "--dart-define=APP_CHANNEL=${APP_CHANNEL}"
}

# Set CFBundleDisplayName inside a built .app (macOS / iOS Payload).
set_bundle_display_name() {
  local plist="$1"
  local name="$2"
  [[ -f "$plist" ]] || return 1
  if /usr/libexec/PlistBuddy -c "Print :CFBundleDisplayName" "$plist" >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName ${name}" "$plist"
  else
    /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string ${name}" "$plist"
  fi
}

# 修改 Info.plist 后必须重新 ad-hoc 签名，否则 Gatekeeper / App Sandbox
# 会因 “invalid Info.plist (plist or signature have been modified)” 直接闪退。
resign_macos_app_adhoc() {
  local app_path="$1"
  local ents="${2:-}"
  [[ -d "$app_path" ]] || return 1

  if [[ -z "$ents" ]]; then
    if [[ -n "${ROOT_DIR:-}" && -f "${ROOT_DIR}/macos/Runner/Release.entitlements" ]]; then
      ents="${ROOT_DIR}/macos/Runner/Release.entitlements"
    fi
  fi

  if [[ -n "$ents" && -f "$ents" ]]; then
    codesign --force --deep --sign - --entitlements "$ents" "$app_path"
  else
    codesign --force --deep --sign - "$app_path"
  fi
}

set_macos_app_display_name() {
  local app_path="$1"
  local name="${2:-$(app_display_name)}"
  set_bundle_display_name "${app_path}/Contents/Info.plist" "$name" || return 1
  resign_macos_app_adhoc "$app_path" || {
    echo "warn: 修改显示名后重新签名失败：${app_path}" >&2
    return 1
  }
}
