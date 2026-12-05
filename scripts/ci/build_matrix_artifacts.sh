#!/usr/bin/env bash
set -euo pipefail

platform="${1:-}"
arch="${2:-}"
require_signing="${3:-${REQUIRE_ANDROID_SIGNING:-false}}"

branch_name="${BUILD_REF_OVERRIDE:-${GITHUB_REF_NAME:-${BRANCH_NAME:-$(git rev-parse --abbrev-ref HEAD)}}}"
if [[ -z "$branch_name" || "$branch_name" == "HEAD" ]]; then
  branch_name="unknown"
fi
build_id="${BUILD_ID:-$(git rev-parse --short HEAD)}"
build_id="${build_id:0:7}"
build_date="${BUILD_DATE:-$(date -u '+%Y-%m-%d')}"
account_deletion_enabled="${XCONNECT_ACCOUNT_DELETION_ENABLED:-true}"
export BRANCH="$branch_name" BUILD_ID="$build_id" BUILD_DATE="$build_date" \
  XCONNECT_ACCOUNT_DELETION_ENABLED="$account_deletion_enabled"

flutter_build_metadata=(
  --dart-define=BRANCH_NAME="$branch_name"
  --dart-define=BUILD_ID="$build_id"
  --dart-define=BUILD_DATE="$build_date"
  --dart-define=XCONNECT_ACCOUNT_DELETION_ENABLED="$account_deletion_enabled"
)

flutter pub get

case "$platform" in
  linux)
    linux_cc="${CC:-$(command -v clang)}"
    linux_cxx="${CXX:-$(command -v clang++)}"
    CC="$linux_cc" CXX="$linux_cxx" ./build_scripts/build_linux.sh
    flutter test --reporter expanded
    CC="$linux_cc" CXX="$linux_cxx" flutter build linux --release -v "${flutter_build_metadata[@]}"
    bash ./build_scripts/package_linux_bundle.sh
    if ! command -v nfpm >/dev/null 2>&1; then
      go install github.com/goreleaser/nfpm/v2/cmd/nfpm@v2.43.3
      export PATH="$(go env GOPATH)/bin:$PATH"
    fi
    bash ./build_scripts/package_linux_native_packages.sh
    ;;
  windows)
    ./build_scripts/build_windows.sh
    flutter build windows --release "${flutter_build_metadata[@]}"
    pwsh -File ./build_scripts/package_windows_bundle.ps1
    pwsh -File ./build_scripts/package_windows_single_file.ps1
    pwsh -File ./build_scripts/package_windows_msi.ps1
    ;;
  macos)
    XCONNECT_SKIP_MACOS_BUILD_LOCK=1 XCONNECT_MACOS_NO_CODESIGN=1 make "build-macos-${arch}"
    ;;
  android)
    ./build_scripts/build_android_apk.sh "$require_signing"
    ;;
  ios)
    IOS_NO_CODESIGN=1 ./build_scripts/build_ios_ipa.sh
    (
      cd build/ios/iphoneos
      rm -f xconnect.app.zip
      zip -qry xconnect.app.zip Runner.app
    )
    ;;
  *)
    echo "Unsupported platform: $platform" >&2
    exit 1
    ;;
esac
