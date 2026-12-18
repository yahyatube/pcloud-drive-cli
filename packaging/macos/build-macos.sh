#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
    echo "Error: Run this script on your macOS machine."
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
cd "$REPO_ROOT"

if ! command -v xcode-select >/dev/null 2>&1 || ! xcode-select -p >/dev/null 2>&1; then
    echo "Installing Xcode Command Line Tools..."
    xcode-select --install
    echo "Re-run this script after Command Line Tools finish installing."
    exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
    echo "Error: Homebrew is required. Install it from https://brew.sh"
    exit 1
fi

echo "==> Checking Homebrew dependencies..."
for pkg in pkg-config readline sqlite; do
    brew list "$pkg" >/dev/null 2>&1 || brew install "$pkg"
done

if ! brew list mbedtls@3 >/dev/null 2>&1 && ! brew list mbedtls >/dev/null 2>&1; then
    brew install mbedtls@3 || brew install mbedtls
fi

echo "==> Checking macOS FUSE backend (macFUSE or FUSE-T)..."
FUSE_BACKEND="$(./detect_fuse.sh || true)"
if [ "$FUSE_BACKEND" = "NONE" ] || [ -z "$FUSE_BACKEND" ]; then
    echo ""
    echo "No macOS FUSE driver detected!"
    echo "Install ONE of the following:"
    echo "  Option A (Recommended - no kernel extension needed): brew install --cask fuse-t"
    echo "  Option B (Traditional macFUSE):                      brew install --cask macfuse"
    echo ""
    exit 1
fi
echo "==> Detected FUSE backend: ${FUSE_BACKEND}"

echo "==> Compiling hardened pcloud-drive-cli for macOS ($(uname -m))..."
make clean
make -j"$(sysctl -n hw.ncpu)" all

BIN_DEST="${HOME}/.local/bin"
mkdir -p "$BIN_DEST"
install -m 755 ./pcloudcc "${BIN_DEST}/pcloudcc"

echo ""
echo "==> Build & install complete: ${BIN_DEST}/pcloudcc"
echo ""
echo "Next steps:"
echo "  1. First-time login (saves auth token securely in ~/.pcloud/data.db):"
echo "     ${BIN_DEST}/pcloudcc -u YOUR_EMAIL -p -s -r -m \"\$HOME/pCloudDrive\""
echo "     (If you use 2FA, add: -t 123456)"
echo "     Wait for ~/pCloudDrive to appear in Finder, then stop cleanly with:"
echo "     pkill -TERM pcloudcc"
echo ""
echo "  2. For auto-start on login:"
echo "     Edit packaging/macos/com.pcloud.pcloudcc.plist (set YOUR_EMAIL and YOUR_USERNAME),"
echo "     then run:"
echo "     cp packaging/macos/com.pcloud.pcloudcc.plist ~/Library/LaunchAgents/"
echo "     launchctl load -w ~/Library/LaunchAgents/com.pcloud.pcloudcc.plist"
