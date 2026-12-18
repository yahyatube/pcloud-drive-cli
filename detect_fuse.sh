#!/bin/bash
# Detect FUSE backend on macOS (macFUSE or FUSE-T) or Linux (FUSE3 / FUSE2)

UNAME_S="$(uname -s)"

if [ "$UNAME_S" = "Darwin" ]; then
    # Prefer macFUSE if installed, otherwise FUSE-T
    if command -v pkg-config >/dev/null 2>&1; then
        if pkg-config --exists fuse 2>/dev/null; then
            echo "MACFUSE"
            exit 0
        fi
        if pkg-config --exists fuse-t 2>/dev/null; then
            echo "FUSET"
            exit 0
        fi
    fi

    if [ -f "/usr/local/include/fuse/fuse.h" ] || [ -f "/Library/Frameworks/macFUSE.framework/Headers/fuse.h" ]; then
        echo "MACFUSE"
        exit 0
    fi

    if [ -f "/usr/local/include/fuse-t/fuse.h" ] || [ -f "/opt/homebrew/include/fuse-t/fuse.h" ]; then
        echo "FUSET"
        exit 0
    fi

    echo "NONE"
    exit 1
fi

# Linux fallback
if command -v pkg-config >/dev/null 2>&1; then
    if pkg-config --exists fuse3 2>/dev/null; then
        echo "FUSE3"
        exit 0
    elif pkg-config --exists fuse 2>/dev/null; then
        echo "FUSE2"
        exit 0
    fi
fi

echo "NONE"
exit 1
