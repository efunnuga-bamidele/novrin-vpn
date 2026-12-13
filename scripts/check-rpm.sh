#!/usr/bin/bash
# Check a built RPM (CI, in a Fedora container, as root): rpmlint without errors, exactly the files
# and modes of packaging/files-expected.txt, installs with its dependencies, the commands it runs are
# there afterwards, and the kill switch unit is enabled by the preset.
# usage: scripts/check-rpm.sh dist/novrin-vpn-X.Y.Z-1.noarch.rpm
set -euo pipefail
cd "$(dirname "$0")/.."
rpm="${1:?usage: scripts/check-rpm.sh RPM}"
unit=novrin-vpn-killswitch.service

echo "== rpmlint (errors fail, warnings are printed)"
rpmlint "${rpm}"

echo "== files and modes against packaging/files-expected.txt (regular files; directories not listed)"
rpm -qp --dump "${rpm}" | while read -r path _ _ _ mode _; do
    [[ "${mode}" == 0100* ]] || continue
    printf '%04o %s\n' "$((8#${mode} & 8#7777))" "${path}"
done | LC_ALL=C sort -k2 > dist/files-actual.txt
if ! diff -u packaging/files-expected.txt dist/files-actual.txt; then
    echo "the RPM's files differ from packaging/files-expected.txt (diff above)" >&2
    exit 1
fi

echo "== dnf install"
dnf -y install "./${rpm}"

echo "== commands the package runs"
for cmd in bash timeout mktemp shred stat awk sed grep find getent curl python3 \
        nmcli nft pkexec setsid systemctl plasmawindowed; do
    command -v "${cmd}" >/dev/null || { echo "missing after install: ${cmd}" >&2; exit 1; }
done
[[ -f /usr/lib64/qt6/qml/org/kde/plasma/plasma5support/qmldir || -f /usr/lib/qt6/qml/org/kde/plasma/plasma5support/qmldir ]] \
    || { echo "missing after install: QML module org.kde.plasma.plasma5support" >&2; exit 1; }

echo "== ${unit} enabled by the preset"
if [[ "$(systemctl is-enabled "${unit}" 2>&1)" != enabled ]]; then
    echo "not enabled by %post; applying the preset by hand to check the preset file"
    systemctl preset "${unit}"
fi
state="$(systemctl is-enabled "${unit}" 2>&1)" || true
[[ "${state}" == enabled ]] || { echo "${unit} is ${state}, not enabled" >&2; exit 1; }
echo "${unit}: ${state}"
