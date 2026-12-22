#!/bin/bash
# prepare-mac.sh: gets what the Mac build bundles but git does not keep, before scripts/build-app.sh runs.
#   vendor/arm64/wg, vendor/arm64/wireguard-go   Homebrew's WireGuard tools (brew install wireguard-tools),
#                                                 copied only if they link nothing but macOS's own libraries
#   build/icon.png                                the app icon, 1024 px, from the Linux icon
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd -P)"
REPO="$(cd "${HERE}/.." && pwd -P)"
VENDOR="${HERE}/vendor/arm64"
BREW_BIN="${HOMEBREW_PREFIX:-/opt/homebrew}/bin"

# A binary copied into the app must only link /usr/lib or /System libraries (no Homebrew dylibs).
check_links() {  # FILE
    local lib
    while read -r lib; do
        case "${lib}" in
            /usr/lib/*|/System/*) ;;
            *) echo "prepare-mac: $1 links ${lib}, which is not part of macOS" >&2; exit 1 ;;
        esac
    done < <(otool -L "$1" | tail -n +2 | awk '{print $1}')
}

mkdir -p "${VENDOR}"
for tool in wg wireguard-go; do
    src="${BREW_BIN}/${tool}"
    if [[ ! -x "${src}" ]]; then
        echo "prepare-mac: ${src} not found; run: brew install wireguard-tools" >&2
        exit 1
    fi
    real="$(realpath "${src}")"
    check_links "${real}"
    /bin/cp -f "${real}" "${VENDOR}/${tool}"
    /bin/chmod 0755 "${VENDOR}/${tool}"
done

mkdir -p "${HERE}/build"
svg="${REPO}/linux/icons/hicolor/scalable/apps/org.novrin.vpn.svg"
png="${REPO}/linux/icons/hicolor/256x256/apps/org.novrin.vpn.png"
tmp="$(mktemp -d)"
trap '/bin/rm -rf -- "${tmp}"' EXIT
if [[ -f "${svg}" ]] && qlmanage -t -s 1024 -o "${tmp}" "${svg}" >/dev/null 2>&1 && [[ -f "${tmp}/$(basename "${svg}").png" ]]; then
    sips -z 1024 1024 "${tmp}/$(basename "${svg}").png" --out "${HERE}/build/icon.png" >/dev/null
else
    sips -z 1024 1024 "${png}" --out "${HERE}/build/icon.png" >/dev/null
fi
echo "prepare-mac: vendor/arm64 (wg, wireguard-go) and build/icon.png are ready"
