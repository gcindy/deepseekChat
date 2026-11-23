#!/usr/bin/env bash
# Install iOS pods. SDWebImage / SwiftyGif are vendored under ios/third_party
# so pod install does not need to clone them from GitHub.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

export LANG="${LANG:-en_US.UTF-8}"
export LC_ALL="${LC_ALL:-en_US.UTF-8}"
export COCOAPODS_DISABLE_STATS=true

if [[ ! -f ios/third_party/SDWebImage/SDWebImage.podspec ]]; then
  echo "Missing ios/third_party/SDWebImage — restore vendored pods first." >&2
  exit 1
fi
if [[ ! -f ios/third_party/SwiftyGif/SwiftyGif.podspec ]]; then
  echo "Missing ios/third_party/SwiftyGif — restore vendored pods first." >&2
  exit 1
fi

echo "==> flutter pub get"
flutter pub get

echo "==> pod install"
cd ios
rm -rf Pods Podfile.lock .symlinks
pod install "$@"

echo "==> done. Next: flutter run"
