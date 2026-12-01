#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${1:-}"
TARGET_ARCH="${2:-}"

if [ -z "$APP_BUNDLE" ]; then
  echo "usage: $0 <app_bundle_path> [arm64|amd64]" >&2
  exit 1
fi

case "$APP_BUNDLE" in
  /*) ;;
  *) APP_BUNDLE="$ROOT_DIR/$APP_BUNDLE" ;;
esac

if [ ! -d "$APP_BUNDLE" ]; then
  echo "app bundle not found: $APP_BUNDLE" >&2
  exit 1
fi

if [ -z "$TARGET_ARCH" ]; then
  MACHINE_ARCH="$(uname -m)"
  case "$MACHINE_ARCH" in
    arm64)
      TARGET_ARCH="arm64"
      ;;
    x86_64)
      TARGET_ARCH="amd64"
      ;;
    *)
      echo "unsupported machine arch: $MACHINE_ARCH" >&2
      exit 1
      ;;
  esac
fi

if [ "$TARGET_ARCH" != "arm64" ] && [ "$TARGET_ARCH" != "amd64" ]; then
  echo "unsupported target arch: $TARGET_ARCH" >&2
  exit 1
fi

if ! command -v go >/dev/null 2>&1; then
  echo "go is required to package runtime mcp server" >&2
  exit 1
fi

SERVER_SRC="$ROOT_DIR/tools/xconnect-mcp-server"
if [ ! -f "$SERVER_SRC/main.go" ]; then
  echo "xconnect-mcp-server source not found: $SERVER_SRC" >&2
  exit 1
fi

RUNTIME_DIR="$APP_BUNDLE/Contents/Resources/runtime-tools/xconnect-mcp"
mkdir -p "$RUNTIME_DIR"

BIN_PATH="$RUNTIME_DIR/xconnect-mcp-server"
LAUNCHER_PATH="$RUNTIME_DIR/start-xconnect-mcp-server.sh"
README_PATH="$RUNTIME_DIR/README.txt"

build_attempt=1
build_attempt_limit=3
retry_delay=2
while :; do
  if build_output="$(
    cd "$SERVER_SRC" &&
      CGO_ENABLED=0 GOOS=darwin GOARCH="$TARGET_ARCH" go build \
        -trimpath -ldflags='-s -w' -o "$BIN_PATH" . 2>&1
  )"; then
    [ -z "$build_output" ] || printf '%s\n' "$build_output"
    break
  else
    build_status=$?
    [ -z "$build_output" ] || printf '%s\n' "$build_output" >&2
    if [ "$build_attempt" -ge "$build_attempt_limit" ] ||
      ! printf '%s\n' "$build_output" | grep -Eiq \
        'TLS handshake timeout|i/o timeout|connection reset by peer|unexpected EOF|context deadline exceeded|HTTP (429|5[0-9][0-9])'; then
      exit "$build_status"
    fi
    echo "Transient Go module download failure; retrying runtime MCP build ($((build_attempt + 1))/$build_attempt_limit) in ${retry_delay}s..." >&2
    sleep "$retry_delay"
    retry_delay=$((retry_delay * 2))
    build_attempt=$((build_attempt + 1))
  fi
done

cat > "$LAUNCHER_PATH" <<'LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Runtime mode: no repo is required; server will inspect standard macOS paths.
exec "$SCRIPT_DIR/xconnect-mcp-server"
LAUNCHER
chmod +x "$LAUNCHER_PATH"

cat > "$README_PATH" <<'README'
XConnect Runtime MCP Server

- Binary: ./xconnect-mcp-server
- Launcher: ./start-xconnect-mcp-server.sh
- Transport: stdio (MCP)

This runtime package is embedded inside the macOS app bundle to support
post-install debugging and external MCP-based orchestration.
README

# Re-sign the app bundle after injecting runtime tools to preserve code
# signature integrity.  Without this, macOS will refuse to launch the
# PacketTunnel Network Extension (NEVPNConnectionErrorDomain code 12).
CS_INFO="$(codesign -dvvv "$APP_BUNDLE" 2>&1 || true)"
AUTHORITY="$(printf '%s\n' "$CS_INFO" | grep '^Authority=' | head -1 | sed 's/^Authority=//' || true)"
if [ -n "$AUTHORITY" ] && [ "$AUTHORITY" != "-" ]; then
  # Workaround for ambiguous certificates (e.g. multiple "Apple Development: Name" in keychain)
  SIGN_IDENTITY=$(security find-identity -v -p codesigning | grep "$AUTHORITY" | head -n 1 | awk '{print $2}')
  if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$AUTHORITY"
  fi
  echo "re-signing app bundle with: $SIGN_IDENTITY ($AUTHORITY) preserving entitlements"
  codesign --force --deep --sign "$SIGN_IDENTITY" --timestamp=none --preserve-metadata=identifier,entitlements,flags "$APP_BUNDLE"
else
  echo "⚠️  no signing identity found on app bundle; skipping re-sign"
fi

echo "runtime mcp packaged: $RUNTIME_DIR"
