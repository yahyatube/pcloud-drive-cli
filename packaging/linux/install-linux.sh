#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BIN_DEST="${HOME}/.local/bin"
SYSTEMD_DIR="${HOME}/.config/systemd/user"
CONF_DIR="${HOME}/.config/pcloudcc"

echo "==> Building hardened pcloud-drive-cli for Linux (FUSE3/2 + mbedTLS 3)..."
cd "$REPO_ROOT"
make -j"$(nproc)" all

echo "==> Installing binary to ${BIN_DEST}/pcloudcc ..."
mkdir -p "$BIN_DEST" "$SYSTEMD_DIR" "$CONF_DIR"
chmod 700 "$CONF_DIR"
install -m 755 ./pcloudcc "${BIN_DEST}/pcloudcc"
install -m 644 "${SCRIPT_DIR}/pcloudcc.service" "${SYSTEMD_DIR}/pcloudcc.service"

if [ ! -f "${CONF_DIR}/env" ]; then
    cat > "${CONF_DIR}/env" <<EOF
# Set your pCloud account email here:
PCLOUD_USER=your-email@example.com
# Virtual drive mount point:
PCLOUD_MOUNT=${HOME}/pCloudDrive
# Disk cache size in GB (1 to 1024):
PCLOUD_CACHE_GB=10
EOF
    chmod 600 "${CONF_DIR}/env"
    echo "==> Created template config at ${CONF_DIR}/env (chmod 600)"
fi

systemctl --user daemon-reload

cat <<EOF

Done! Next steps:
  1. First-time login (saves auth token securely in ~/.pcloud/data.db):
     ${BIN_DEST}/pcloudcc -u YOUR_EMAIL -p -s -r -m "\$HOME/pCloudDrive"
     (If you use 2FA, add: -t 123456)
     Wait until your files appear in ~/pCloudDrive, then stop cleanly with:
     pkill -TERM pcloudcc

  2. Edit ${CONF_DIR}/env and set PCLOUD_USER to your pCloud email.

  3. Enable automatic startup on login:
     systemctl --user enable --now pcloudcc.service
     systemctl --user status pcloudcc.service
EOF
