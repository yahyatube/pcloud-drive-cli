# pcloud-drive-cli

Hardened, lightweight, cross-platform headless console client and native FUSE virtual drive for **pCloud** on **Linux** and **macOS** (Apple Silicon & Intel).

Built on pCloud's **native binary streaming protocol** (TLS 1.2 + SHA-256 public-key pinning) — **no Electron GUI, no REST OAuth API, no third-party relay, and zero Shared Link Traffic consumption.**

---

## Features & Hardening

- **Cross-platform single codebase:**
  - **Linux (x86_64 / ARM64):** Native FUSE 3 (or FUSE 2), `inotify`/`epoll`, `libudev`, `mbedTLS 3.x`, `systemd --user` auto-start unit.
  - **macOS (Apple Silicon & Intel):** Native `FSEvents`, `kqueue` `/Volumes` monitor, `dispatch_semaphore`, `arc4random_buf` + `memset_s`, `macFUSE` / `FUSE-T` with `-onoappledouble`, `LaunchAgent` auto-start plist.
- **Security hardening:**
  - AEAD-only TLS 1.2 ciphersuites with Perfect Forward Secrecy (`ChaCha20-Poly1305`, `ECDHE-AES-GCM`, `DHE-AES-GCM`); legacy CBC suites removed.
  - Strict CA chain verification + SHA-256 RSA public-key pinning.
  - Owner-only local state & IPC permissions: `~/.pcloud` (`0700`), `prpc.sock` (`0600` via `SUN_LEN`), SysV shared memory (`0600`), process `umask(0077)`.
  - Sensitive RPC payloads (`STARTCRYPTO`, `SENDAUTH`, `SENDAUTHSAVE`, `SENDTFA`) redacted from logs and wiped from memory.
  - Eliminated `/bin/sh -c` shell execution in `pfile_run_update` (replaced with `execlp`).
  - Hardened release builds (`-fstack-protector-strong`, `-D_FORTIFY_SOURCE=2`, Full RELRO + PIE on Linux).
- **Long-term reliability & performance:**
  - Fixed connection-pool semaphore leak on failed connects (prevents permanent deadlock after temporary network outages).
  - Fixed `mbedtls_ssl_config_free` memory leak on closed TLS connections.
  - Indefinite foreground service loop (replaced legacy 4-day `sleep(360000)`) with clean `SIGTERM`/`SIGINT` shutdown for `systemd` and `launchd`.
  - Tuned TCP keepalive (`30s` idle / `10s` interval / `3` probes) and safe `RLIMIT_NOFILE` raise (up to `8192`).
  - 64-bit safe `plocks` counters on x86_64 and ARM64 (Apple Silicon) + 512 KB demand-paged thread stack.

---

## Quick Start — Linux (Arch / CachyOS / Debian / Fedora)

### Dependencies
- **Arch / CachyOS:** `sudo pacman -S base-devel fuse3 mbedtls3 sqlite zlib readline`
- **Debian / Ubuntu:** `sudo apt install build-essential pkg-config libfuse3-dev libmbedtls-dev libsqlite3-dev zlib1g-dev libreadline-dev libudev-dev`
- **Fedora:** `sudo dnf install gcc-c++ make pkg-config fuse3-devel mbedtls-devel sqlite-devel zlib-devel readline-devel systemd-devel`

### Build, Test & Install
```bash
git clone https://github.com/yahyatube/pcloud-drive-cli.git
cd pcloud-drive-cli
./packaging/linux/install-linux.sh
```
*(Optional: run `make check` to execute all 19 unit test suites.)*

### First-Time Login & Auto-Start (`systemd --user`)
```bash
# Authenticate once and save token in ~/.pcloud/data.db (add -t 123456 for 2FA):
~/.local/bin/pcloudcc -u YOUR_EMAIL -p -s -r -m "$HOME/pCloudDrive"

# Verify files appear in ~/pCloudDrive, then stop gracefully:
pkill -TERM pcloudcc

# Set PCLOUD_USER in ~/.config/pcloudcc/env, then enable auto-start:
systemctl --user enable --now pcloudcc.service
```

---

## Quick Start — macOS (Apple Silicon & Intel)

### 1. Install a macOS FUSE driver (pick one)
```bash
# Option A (Recommended — no kernel extension required):
brew install --cask fuse-t

# Option B (Traditional macFUSE):
brew install --cask macfuse
```

### 2. Build & Install
```bash
git clone https://github.com/yahyatube/pcloud-drive-cli.git
cd pcloud-drive-cli
./packaging/macos/build-macos.sh
```

### 3. First-Time Login & Auto-Start (`LaunchAgent`)
```bash
~/.local/bin/pcloudcc -u YOUR_EMAIL -p -s -r -m "$HOME/pCloudDrive"
# After ~/pCloudDrive mounts in Finder, stop gracefully:
pkill -TERM pcloudcc

# Edit YOUR_USERNAME and YOUR_EMAIL in packaging/macos/com.pcloud.pcloudcc.plist, then:
cp packaging/macos/com.pcloud.pcloudcc.plist ~/Library/LaunchAgents/
launchctl load -w ~/Library/LaunchAgents/com.pcloud.pcloudcc.plist
```

---

## Credits & License

Derived from [pCloud/console-client](https://github.com/pCloud/console-client) (pCloud Ltd.) and [lneely/pcloudcc-lneely](https://github.com/lneely/pcloudcc-lneely).  
This is an independent community-maintained project and is not affiliated with pCloud Ltd.  
Licensed under the **BSD 3-Clause License** — see [LICENSE](./LICENSE).
