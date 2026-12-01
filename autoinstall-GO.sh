#!/bin/sh
# AWG-Go auto installer (BusyBox / ash compatible)
# Работает с SNAPSHOT, строго берёт текущий tag
# unzip устанавливается автоматически
# Download: curl first, wget fallback

set -e

REPO="samara1531/awg2"
API="https://api.github.com/repos/$REPO/releases?per_page=100"
TMP="/tmp/awg-go-install"

# --- cleanup при любом завершении ---
trap 'rm -rf "$TMP"' EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$TMP"
cd "$TMP" || exit 1

# --- универсальная загрузка curl / wget ---
download_file() {
    URL="$1"
    OUTPUT="$2"

    rm -f "$OUTPUT"

    if command -v curl >/dev/null 2>&1; then
        echo "[*] Trying curl..."
        if curl -fsSL "$URL" -o "$OUTPUT"; then
            return 0
        fi
        echo "[!] curl failed, trying wget..."
        rm -f "$OUTPUT"
    else
        echo "[*] curl not found, using wget..."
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

echo "[*] Detecting OpenWrt..."

# --- system info ---
. /etc/openwrt_release

REL="$DISTRIB_RELEASE"
TARGET="$DISTRIB_TARGET"
TARGET_DASH="$(echo "$TARGET" | tr '/' '-')"

echo "[*] OpenWrt release: $REL"
echo "[*] Target: $TARGET"

# --- detect package manager ---
if command -v opkg >/dev/null 2>&1; then
    PM="opkg"
elif command -v apk >/dev/null 2>&1; then
    PM="apk"
else
    echo "[ERROR] No package manager found"
    exit 1
fi

echo "[*] Package manager: $PM"

# --- install unzip if missing ---
INDEX_UPDATED=0

if ! command -v unzip >/dev/null 2>&1; then
    echo "[*] unzip not found, installing..."

    if [ "$PM" = "opkg" ]; then
        opkg update || echo "[!] Failed to update opkg lists, continuing..."
        INDEX_UPDATED=1
        opkg install unzip || {
            echo "[ERROR] Failed to install unzip"
            exit 1
        }
    else
        apk update || echo "[!] Failed to update apk lists, continuing..."
        INDEX_UPDATED=1
        apk add unzip || {
            echo "[ERROR] Failed to install unzip"
            exit 1
        }
    fi

    if ! command -v unzip >/dev/null 2>&1; then
        echo "[ERROR] unzip installation failed"
        exit 1
    fi

    echo "[+] unzip installed successfully"
fi

# --- fetch releases ---
echo "[*] Fetching releases info..."
download_file "$API" releases.json || exit 1

# --- find ZIP strictly by release + target ---
echo "[*] Searching matching build..."

ZIP_URL="$(grep 'browser_download_url' releases.json |
    grep -F "/download/$REL/" |
    grep -F "$TARGET_DASH" |
    grep '\.zip"' |
    head -n 1 |
    cut -d '"' -f 4)"

if [ -z "$ZIP_URL" ]; then
    echo "[ERROR] No matching build for:"
    echo "    release: $REL"
    echo "    target : $TARGET_DASH"
    exit 1
fi

echo "[+] Found zip:"
echo "    $ZIP_URL"

# --- download ---
echo "[*] Downloading..."
download_file "$ZIP_URL" awg.zip || exit 1

# --- unpack ---
echo "[*] Extracting archive..."
unzip -o awg.zip >/dev/null || {
    echo "[ERROR] ZIP extraction failed"
    exit 1
}

# --- update package indexes ---
if [ "$INDEX_UPDATED" -eq 0 ]; then
    if [ "$PM" = "opkg" ]; then
        echo "[*] Updating opkg package lists..."
        opkg update || echo "[!] Failed to update opkg lists, continuing..."
    else
        echo "[*] Updating apk package lists..."
        apk update || echo "[!] Failed to update apk lists, continuing..."
    fi
fi

echo "[*] Installing packages via $PM"

INST_GO=0
INST_TOOLS=0
INST_LUCI=0

# --- install package function ---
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
        amneziawg-go)
            INST_GO=1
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

# --- install packages ---
install_package amneziawg-go || exit 1
install_package amneziawg-tools || exit 1
install_package luci-proto-amneziawg || exit 1

# Russian translation is optional
install_package luci-i18n-amneziawg-ru || 
    echo "[!] Russian translation not installed"

# --- finish ---
echo
echo "=================================="
echo "[+] AWG-Go installation finished"
echo "=================================="

if [ "$INST_GO" -eq 1 ] &&
   [ "$INST_TOOLS" -eq 1 ] &&
   [ "$INST_LUCI" -eq 1 ]; then
    echo
    echo "[!] Reboot required to apply changes"
    echo "[!] Для применения изменений требуется перезагрузка роутера"
fi
