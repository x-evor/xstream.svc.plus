#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
IOS_DIR="$ROOT_DIR/ios"
PODFILE_LOCK="$IOS_DIR/Podfile.lock"
MANIFEST_LOCK="$IOS_DIR/Pods/Manifest.lock"
GENERATED_XCCONFIG="$IOS_DIR/Flutter/Generated.xcconfig"

if [[ ! -f "$PODFILE_LOCK" ]]; then
  echo "error: iOS Podfile.lock is missing. Restore the tracked lockfile before building." >&2
  exit 1
fi

if [[ ! -f "$GENERATED_XCCONFIG" ]]; then
  echo "error: $GENERATED_XCCONFIG is missing. Run 'flutter pub get' from the repository root, then build again." >&2
  exit 1
fi

flutter_root="$(sed -n 's/^FLUTTER_ROOT=//p' "$GENERATED_XCCONFIG" | head -n 1)"
if [[ -z "$flutter_root" ]]; then
  echo "error: FLUTTER_ROOT is missing from $GENERATED_XCCONFIG. Run 'flutter pub get' before building." >&2
  exit 1
fi

if [[ ! -f "$MANIFEST_LOCK" ]] || ! cmp -s "$PODFILE_LOCK" "$MANIFEST_LOCK"; then
  if ! command -v pod >/dev/null 2>&1 && command -v ruby >/dev/null 2>&1; then
    gem_bin="$(ruby -rrubygems -e 'print File.join(Gem.user_dir, "bin")')"
    export PATH="$gem_bin:$PATH"
  fi
  if ! command -v pod >/dev/null 2>&1; then
    echo "error: CocoaPods was not found in PATH or the Ruby user gem directory. Install CocoaPods, then build again." >&2
    exit 1
  fi
  echo ">>> Synchronizing iOS Pods from the committed Podfile.lock..."
  (
    cd "$IOS_DIR"
    pod install --deployment
  )
fi

if [[ ! -f "$MANIFEST_LOCK" ]] || ! cmp -s "$PODFILE_LOCK" "$MANIFEST_LOCK"; then
  echo "error: CocoaPods did not produce a Manifest.lock matching ios/Podfile.lock." >&2
  exit 1
fi

echo ">>> iOS CocoaPods lockfiles are synchronized."
