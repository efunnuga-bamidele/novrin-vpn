#!/usr/bin/env bash
# Render the Novrin VPN plasmoid offscreen, one PNG per state, without plasmashell or the live
# desktop: tools/render/grabber loads contents/ui/main.qml with stand-ins for the plasmoid, the
# executable DataSource (a mock novrin-vpn, stubs/.../plasma5support/MockCli.js) and i18n().
# Dev only: not packaged into the RPM, not run by CI.
#
# Usage: tools/render/render-vpn.sh OUTDIR [PREFIX]
#   writes OUTDIR/PREFIXempty.png (no profiles yet), …disconnected, …connecting, …connected (the app
#   window's Home), …blocked, …profiles, …settings (its sheets), …server and …server-local (the
#   server PC's Home), …add-device-qr (a device just added: its QR sheet), …popup-off,
#   …popup-connected, …popup-server (the tray popup), …focus (connected, five Tab presses) and
#   …connected-violet, …connected-emerald, …connected-ember (the other colour styles).
#   PREFIX defaults to "vpn-desktop-".
#   tools/render/render-vpn.sh OUTDIR PREFIX kit renders only the design kit's sheet
#   (tools/render/KitGallery.qml) to OUTDIR/PREFIXkit.png.
#
# Where it runs: a distrobox container with Qt 6 development files (qt6-base-dev, qt6-declarative-dev,
# g++, pkg-config) builds the grabber; it runs on the host's Qt, Kirigami and Plasma libraries under
# /run/host through the host's dynamic loader, so the real Kirigami, Plasma components and the
# Novrin theme draw it. Nothing is installed on the host and no live-session service is reached:
# the session bus is cut off and config, cache and data go to .scratch/render/home.
#
# Look: RENDER_SCHEME (colour scheme, default NovrinEmber), RENDER_PLASMA_THEME (default novrin),
# RENDER_ICON_THEME (default NovrinEmber), RENDER_FONT (default Inter,10).
# One render by hand: tools/render/render-vpn.sh OUTDIR "" STATE [--page N] [--mode popup] [--size WxH] [--tab N]
#   [--add-device NAME] [--colour-style novrin|violet|emerald|ember]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
MAIN="${REPO}/linux/plasmoid/org.novrin.vpn/contents/ui/main.qml"
WORK="${REPO}/.scratch/render"
HOST=/run/host
HOSTLIB="${HOST}/usr/lib64"
OUT="${1:?usage: render-vpn.sh OUTDIR [PREFIX]}"
PREFIX="${2-vpn-desktop-}"
mkdir -p "${OUT}" "${WORK}"

for need in "${HOSTLIB}/ld-linux-x86-64.so.2" "${HOSTLIB}/libQt6Quick.so.6" "${HOSTLIB}/qt6/qml/org/kde/kirigami"; do
    [[ -e "${need}" ]] || { echo "render-vpn: ${need} is missing (the host's Qt and Kirigami, seen from a distrobox)" >&2; exit 1; }
done

# --- Build the grabber when its source is newer ---------------------------------------------------
BIN="${WORK}/novrin-vpn-grab"
SRC="${HERE}/grabber/main.cpp"
if [[ ! -x "${BIN}" || "${SRC}" -nt "${BIN}" ]]; then
    if ! { command -v pkg-config >/dev/null && pkg-config --exists Qt6Quick; }; then
        echo "render-vpn: Qt 6 development files are missing; in the container: sudo apt-get install g++ pkg-config qt6-base-dev qt6-declarative-dev" >&2
        exit 1
    fi
    MOC="$(pkg-config --variable=libexecdir Qt6Core)/moc"
    "${MOC}" "${SRC}" -o "${WORK}/main.moc"
    # shellcheck disable=SC2046  # pkg-config prints separate words
    g++ -std=c++17 -O1 -fPIC -I"${WORK}" "${SRC}" -o "${BIN}" $(pkg-config --cflags --libs Qt6Quick Qt6Qml Qt6Gui Qt6Core)
fi

# --- An isolated home with the Novrin look ------------------------------------------------------
H="${WORK}/home"
mkdir -p "${H}/config" "${H}/cache" "${H}/data" "${H}/runtime"
chmod 0700 "${H}/runtime"
SCHEME="${RENDER_SCHEME:-NovrinEmber}"
SCHEME_FILE="${HOST}/usr/share/color-schemes/${SCHEME}.colors"
[[ -r "${SCHEME_FILE}" ]] || { echo "render-vpn: no colour scheme ${SCHEME_FILE}" >&2; exit 1; }
FONT="${RENDER_FONT:-Inter,10}"
{
    # kdeglobals holds the applied scheme's colour groups, as Plasma writes them.
    grep -v '^\[General\]$' "${SCHEME_FILE}" | grep -vE '^(ColorScheme|Name|shadeSortColumn)='
    printf '\n[General]\nColorScheme=%s\nfont=%s,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\n' "${SCHEME}" "${FONT}"
    printf 'smallestReadableFont=%s,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\n' "${FONT%,*},8"
    printf '\n[Icons]\nTheme=%s\n' "${RENDER_ICON_THEME:-NovrinEmber}"
} > "${H}/config/kdeglobals"
printf '[Theme]\nname=%s\n' "${RENDER_PLASMA_THEME:-novrin}" > "${H}/config/plasmarc"
cat > "${H}/fonts.conf" <<EOF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <dir>${HOST}/usr/share/fonts</dir>
  <cachedir>${H}/cache/fontconfig</cachedir>
  <alias><family>sans-serif</family><prefer><family>${FONT%%,*}</family><family>Noto Sans</family></prefer></alias>
</fontconfig>
EOF

# The host's library directories, as its ld.so.conf would list them (libproxy keeps a private one).
LIBPATH="${HOSTLIB}:${HOSTLIB}/libproxy"
while read -r d; do
    if [[ "${d}" == /* && -d "${HOST}${d}" ]]; then LIBPATH+=":${HOST}${d}"; fi
done < <(cat "${HOST}"/etc/ld.so.conf.d/*.conf 2>/dev/null)

grab() {  # grab NAME ARGS…
    env -i HOME="${H}" PATH=/usr/bin:/bin LANG=C.UTF-8 \
        XDG_CONFIG_HOME="${H}/config" XDG_CACHE_HOME="${H}/cache" XDG_DATA_HOME="${H}/data" \
        XDG_RUNTIME_DIR="${H}/runtime" XDG_CONFIG_DIRS="${H}/config" XDG_DATA_DIRS="${HOST}/usr/share" \
        DBUS_SESSION_BUS_ADDRESS=disabled: FONTCONFIG_FILE="${H}/fonts.conf" \
        QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=kde QT_QUICK_BACKEND="${RENDER_QUICK_BACKEND:-software}" \
        QT_PLUGIN_PATH="${HOSTLIB}/qt6/plugins" QML_IMPORT_PATH="${HERE}/stubs:${HOSTLIB}/qt6/qml" \
        RENDER_ICON_THEME="${RENDER_ICON_THEME:-NovrinEmber}" \
        "${HOSTLIB}/ld-linux-x86-64.so.2" --library-path "${LIBPATH}" "${BIN}" \
        --qml "${QML:-${MAIN}}" --out "${OUT}/${PREFIX}$1.png" "${@:2}"
}

if [[ "${3-}" == kit ]]; then  # the design kit's sheet
    QML="${HERE}/KitGallery.qml" grab kit --size 1056x1520
    exit
fi
if [[ $# -ge 3 ]]; then  # one render by hand
    grab "$3" --state "$3" "${@:4}"
    exit
fi
grab empty --state empty
grab disconnected --state off
grab connecting --state connecting
grab connected --state connected
grab blocked --state blocked
grab profiles --state connected --page 1
grab settings --state off --page 2
grab server --state server
grab server-local --state server-local
grab add-device-qr --state server --add-device Phone
grab popup-off --state off --mode popup --size 396x0
grab popup-connected --state connected --mode popup --size 396x0
grab popup-server --state server-local --mode popup --size 396x0
grab focus --state connected --tab 5
for style in violet emerald ember; do
    grab "connected-${style}" --state connected --colour-style "${style}"
done
ls "${OUT}/${PREFIX}"*.png
