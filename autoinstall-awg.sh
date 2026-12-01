
#!/bin/sh
# AWG auto installer for OpenWrt
# BusyBox ash compatible
# curl first, wget fallback
# Supports opkg (23.05-24.10) and apk (25.12+)

set -e

REPO="samara1531/awg2"
API="https://api.github.com/repos/$REPO/releases?per_page=100"
TMP="/tmp/awg-install"

trap 'rm -rf "$TMP"' EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$TMP"
cd "$TMP" || exit 1

# --------------------------------------------------
# Download function: curl -> wget
# --------------------------------------------------

download_file() {
    URL="$1"
    OUTPUT="$2"

    rm -f "$OUTPUT"

    if command -v curl >/dev/null 2>&1; then
        echo "[*] Trying curl..."
        if curl -fsSL "$URL" -o "$OUTPUT"; then
            return 0
        fi
        echo "[!] curl failed, fallback to wget"
        rm -f "$OUTPUT"
    else
        echo "[*] curl not found"
    fi

    if command -v wget >/dev/null 2>&1; then
        echo "[*] Trying wget..."
        if wget -qO "$OUTPUT" "$URL"; then
            return 0
        fi
    fi

    rm -f "$OUTPUT"
    echo "[ERROR] Download failed: $URL"
    return 1
}

# --------------------------------------------------
# Detect OpenWrt
# --------------------------------------------------

echo "[*] Detecting OpenWrt..."

. /etc/openwrt_release

REL="$DISTRIB_RELEASE"
TARGET="$DISTRIB_TARGET"
TARGET_DASH="$(echo "$TARGET" | tr '/' '-')"

echo "[*] Release: $REL"
echo "[*] Target: $TARGET"

# --------------------------------------------------
# Detect package manager
# --------------------------------------------------

if command -v opkg >/dev/null 2>&1; then
    PM="opkg"
elif command -v apk >/dev/null 2>&1; then
    PM="apk"
else
    echo "[ERROR] No package manager found"
    exit 1
fi

echo "[*] Package manager: $PM"

INDEX_UPDATED=0

# --------------------------------------------------
# Install unzip if necessary
# --------------------------------------------------

if ! command -v unzip >/dev/null 2>&1; then
    echo "[*] Installing unzip..."

    if [ "$PM" = "opkg" ]; then
        opkg update || echo "[!] opkg update failed"
        INDEX_UPDATED=1
        opkg install unzip
    else
        apk update || echo "[!] apk update failed"
        INDEX_UPDATED=1
        apk add unzip
    fi

    command -v unzip >/dev/null 2>&1 || {
        echo "[ERROR] unzip installation failed"
        exit 1
    }
fi

# --------------------------------------------------
# Download GitHub releases
# --------------------------------------------------

echo "[*] Fetching releases..."

download_file "$API" releases.json || exit 1

# --------------------------------------------------
# Find matching ZIP
# --------------------------------------------------

echo "[*] Searching matching build..."

ZIP_URL=""

# Special releases
case "$REL" in
    24.10.8|23.05.6)
        echo "[*] Checking ${REL}_v3.0..."

        ZIP_URL="$(grep 'browser_download_url' releases.json |
            grep -F "/download/${REL}_v3.0/" |
            grep -F "$TARGET_DASH" |
            grep '\.zip"' |
            head -n 1 |
            cut -d '"' -f 4)"
        ;;
esac

# Standard release
if [ -z "$ZIP_URL" ]; then
    ZIP_URL="$(grep 'browser_download_url' releases.json |
        grep -F "/download/$REL/" |
        grep -F "$TARGET_DASH" |
        grep '\.zip"' |
        head -n 1 |
        cut -d '"' -f 4)"
fi

if [ -z "$ZIP_URL" ]; then
    echo "[ERROR] No matching build found"
    echo "Release: $REL"
    echo "Target: $TARGET_DASH"
    exit 1
fi

echo "[+] Found:"
echo "$ZIP_URL"

# --------------------------------------------------
# Download ZIP
# --------------------------------------------------

echo "[*] Downloading AWG archive..."

download_file "$ZIP_URL" awg.zip || exit 1

# --------------------------------------------------
# Unpack
# --------------------------------------------------

echo "[*] Extracting archive..."

unzip -o awg.zip >/dev/null || {
    echo "[ERROR] Unzip failed"
    exit 1
}

# --------------------------------------------------
# Update package indexes
# --------------------------------------------------

if [ "$INDEX_UPDATED" -eq 0 ]; then
    echo "[*] Updating package indexes..."

    if [ "$PM" = "opkg" ]; then
        opkg update || echo "[!] opkg update failed"
    else
        apk update || echo "[!] apk update failed"
    fi
fi

# --------------------------------------------------
# Install package function
# --------------------------------------------------

INST_KMOD=0
INST_TOOLS=0
INST_LUCI=0

install_package() {
    PKG="$1"

    FILE="$(find "$TMP" -type f \
        -path "*/awgrelease/*" \
        \( -name "${PKG}_*" -o -name "${PKG}-*" \) |
        head -n 1)"

    if [ -z "$FILE" ]; then
        echo "[!] Package not found: $PKG"
        return 1
    fi

    echo
    echo "[*] Installing $PKG"
    echo "    $FILE"

    if [ "$PM" = "opkg" ]; then
        opkg install "$FILE" || {
            echo "[ERROR] Installation failed: $PKG"
            return 1
        }
    else
        apk add --allow-untrusted "$FILE" || {
            echo "[ERROR] Installation failed: $PKG"
            return 1
        }
    fi

    case "$PKG" in
        kmod-amneziawg)
            INST_KMOD=1
            ;;
        amneziawg-tools)
            INST_TOOLS=1
            ;;
        luci-proto-amneziawg)
            INST_LUCI=1
            ;;
    esac

    return 0
}

# --------------------------------------------------
# Install packages in correct order
# --------------------------------------------------

echo
echo "[*] Installing AWG packages via $PM"

install_package kmod-amneziawg || exit 1
install_package amneziawg-tools || exit 1
install_package luci-proto-amneziawg || exit 1

# Russian translation is optional
install_package luci-i18n-amneziawg-ru || \
    echo "[!] Russian translation not installed"

# --------------------------------------------------
# Finish
# --------------------------------------------------

echo
echo "=================================="
echo "[+] AWG installation completed"
echo "=================================="

if [ "$INST_KMOD" -eq 1 ] &&
   [ "$INST_TOOLS" -eq 1 ] &&
   [ "$INST_LUCI" -eq 1 ]; then
    echo
    echo "[!] Reboot required"
    echo "[!] Требуется перезагрузка роутера"
fi
