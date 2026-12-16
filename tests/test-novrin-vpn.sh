#!/usr/bin/env bash
# Acceptance cases for Novrin VPN 2.0: the novrin-vpn command (a client for the user's own WireGuard
# server), its kill switch root helper, the polkit rule and the boot unit, with stand-ins for nmcli,
# pkexec, nft, shred, loginctl, runuser (the dispatcher must not call it), getent, novrin-server,
# qrencode and the helper's DNS lookup. How the OS image installs them is checked in the OS
# repository (docs/os-side-checks.md).
# Usage: bash tests/test-novrin-vpn.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../linux"
CLI="${RUNTIME}/bin/novrin-vpn"
HELPER="${RUNTIME}/libexec/novrin-vpn-killswitch"
DISPATCHER="${RUNTIME}/networkmanager/61-novrin-vpn-untrusted"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/root" "${WORK}/state" "${WORK}/home" "${WORK}/run" "${WORK}/files"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# Stand-in state lives in ${STATE}/<name>.
fake nmcli <<'BODY'
case "$*" in
    "-t -f NAME,TYPE connection show") cat "${STATE}/nm-profiles" 2>/dev/null ;;
    "-t -f NAME,TYPE,STATE connection show --active") cat "${STATE}/nm-active" 2>/dev/null ;;
    "-t -f NAME,TYPE connection show --active") cut -d: -f1,2 "${STATE}/nm-active" 2>/dev/null ;;
    "-t -f UUID,TYPE connection show") : ;;
    "networking connectivity check") cat "${STATE}/nm-connectivity" 2>/dev/null || echo full ;;
    "-g "*" connection show "*) [[ -f "${STATE}/nm-conn-$5" ]] || exit 10
        sed -n "s/^$2://p" "${STATE}/nm-conn-$5" ;;
    "connection up id "*) [[ -e "${STATE}/nm-up-fail" ]] && exit 4
        { grep -vF "$4:" "${STATE}/nm-active"; printf '%s:wireguard:activated\n' "$4"; } > "${STATE}/nm-active.new" 2>/dev/null
        mv "${STATE}/nm-active.new" "${STATE}/nm-active" ;;
    "connection down id "*) grep -vF "$4:" "${STATE}/nm-active" > "${STATE}/nm-active.new"; mv "${STATE}/nm-active.new" "${STATE}/nm-active" ;;
    "connection import type wireguard file "*)
        if [[ -e "${STATE}/nm-import-fail" ]]; then echo "Error: invalid key $(grep -i privatekey "$6")"; exit 1; fi
        cp "$6" "${STATE}/imported.conf"
        echo "Connection '$(basename "$6" .conf)' (12345678-1234-1234-1234-123456789abc) successfully added." ;;
    "connection modify "*) [[ "$4" == connection.id ]] && echo "$5:wireguard" >> "${STATE}/nm-profiles" ;;
    "connection delete id "*) [[ -e "${STATE}/nm-delete-fail" ]] && exit 1
        grep -vxF "$4:wireguard" "${STATE}/nm-profiles" > "${STATE}/nm-profiles.new"
        grep -lxF "id=$4" "${NOVRIN_VPN_TEST_ROOT}"/etc/NetworkManager/system-connections/*.nmconnection 2>/dev/null | xargs -r rm -f --
        mv "${STATE}/nm-profiles.new" "${STATE}/nm-profiles" ;;
esac
exit 0
BODY
fake pkexec <<'BODY'
[[ "$1" == /usr/libexec/novrin-vpn-killswitch ]] || exit 127
[[ -e "${STATE}/pkexec-deny" ]] && exit 126  # what pkexec gives when the password is not given
shift; exec bash "${HELPER_SRC}" "$@"
BODY
fake nft <<'BODY'
case "$1" in
    -f) [[ -e "${STATE}/nft-refuse" ]] && exit 1
        [[ -e "${STATE}/nft-refuse-endpoints" ]] && grep -q 'Novrin endpoint' "$2" && exit 1
        cp "$2" "${STATE}/nft-table" ;;
    list) [[ -e "${STATE}/nft-table" ]] ;;
    delete) rm -f "${STATE}/nft-table" ;;
esac
BODY
fake shred <<'BODY'
for f; do :; done
rm -f -- "${f}"
BODY
fake loginctl <<'BODY'
case "$*" in
    "show-seat seat0 -p ActiveSession --value") cat "${STATE}/seat0" 2>/dev/null ;;
    "show-session "*" -p Name -p User -p Class") [[ "$2" == "$(cat "${STATE}/seat0")" ]] && cat "${STATE}/session" ;;
    *) exit 1 ;;
esac
BODY
fake runuser <<'BODY'
[[ "$1" == -u && "$3" == -- ]] || exit 1
shift 3; exec "$@"
BODY
fake getent <<'BODY'
[[ "$*" == "passwd alice" ]] && echo "alice:x:1000:1000::${HOME}:/bin/bash"
BODY
fake novrin-vpn <<'BODY'
exec bash "${CLI_SRC}" "$@"
BODY
fake lookup <<'BODY'
[[ -s "${STATE}/lookup-addr" ]] || exit 1
cat "${STATE}/lookup-addr"
BODY
R="${WORK}/root"
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" STATE="${WORK}/state" HELPER_SRC="${HELPER}" CLI_SRC="${CLI}" \
    NOVRIN_VPN_TEST_ROOT="${R}" NOVRIN_VPN_TEST_LOOKUP="${WORK}/bin/lookup" \
    HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" XDG_RUNTIME_DIR="${WORK}/run"
unset XDG_DATA_HOME XDG_CACHE_HOME
run() { bash "${CLI}" "$@"; }
helper() { bash "${HELPER}" "$@"; }
before() {  # before A B: the first log line equal to A comes before the first equal to B
    local a b
    a="$(grep -nxF -- "$1" "${LOG}" | head -n 1 | cut -d: -f1)"; b="$(grep -nxF -- "$2" "${LOG}" | head -n 1 | cut -d: -f1)"
    [[ -n "${a}" && -n "${b}" && "${a}" -lt "${b}" ]]
}
KEY='aGVsbG8gd29ybGQgdGhpcyBpcyBub3QgYSByZWFsIGs='
CONFF="${WORK}/home/.config/novrin/vpn.conf"; mkdir -p "${CONFF%/*}"
LISTF="${WORK}/home/.local/share/novrin/vpn/profiles"
KS_FLAG="${R}/etc/novrin/vpn/killswitch-on"; CHOICE="${R}/etc/novrin/vpn/autoconnect"; mkdir -p "${R}/etc/novrin/vpn"
NMDIR="${R}/etc/NetworkManager/system-connections"; mkdir -p "${NMDIR}"
HOSTS="${R}/etc/novrin/vpn/endpoint-hosts"
RESOLVED="${R}/run/systemd/resolve/resolv.conf"; mkdir -p "${RESOLVED%/*}"
resolvers() {  # the upstream servers systemd-resolved asks (no loopback, no IPv6), and the stub's file
    printf 'nameserver 192.0.2.53\nnameserver 127.0.0.1\nnameserver 192.0.2.54\nnameserver 2001:db8::53\n' > "${RESOLVED}"
    printf 'nameserver 127.0.0.53\nnameserver 192.0.2.99\n' > "${R}/etc/resolv.conf"
}
resolvers
EDITION="${R}/usr/share/novrin/edition"
fresh() {  # fresh [NAME...]: exactly these Novrin profiles, none up, vpn.conf at config_version 2, an empty log
    local p
    : > "${STATE}/nm-profiles"; for p; do echo "Novrin ${p}:wireguard" >> "${STATE}/nm-profiles"; done
    : > "${STATE}/nm-active"; echo config_version=2 > "${CONFF}"; : > "${LOG}"
}
wgfile() {  # wgfile FILE ENDPOINT [ALLOWEDIPS]: a WireGuard file as Novrin Server makes it
    printf '[Interface]\nPrivateKey = %s\nAddress = 10.8.0.2/24\nDNS = 10.8.0.1\n\n[Peer]\nPublicKey = cHVibGlj\nAllowedIPs = %s\nEndpoint = %s\n' \
        "${KEY}" "${3:-0.0.0.0/0}" "$2" > "$1"
}
keyfile() {  # keyfile FILE NAME UUID DEVICE ENDPOINT: a NetworkManager keyfile, with a private key
    printf '[connection]\nid=%s\nuuid=%s\ntype=wireguard\ninterface-name=%s\n\n[wireguard]\nprivate-key=%s\n\n[wireguard-peer.cHVibGlj]\nendpoint=%s\nallowed-ips=0.0.0.0/0;::/0;\n' \
        "$2" "$3" "$4" "${KEY}" "$5" > "${NMDIR}/$1"
    chmod 0600 "${NMDIR}/$1"
}
ks_off() { helper off >/dev/null 2>&1; }  # the table, the boot flag and the recorded state
server_here() { mkdir -p "${EDITION%/*}"; echo server > "${EDITION}"; fake novrin-server < /dev/null; }
no_server() { rm -f "${EDITION}" "${WORK}/bin/novrin-server"; }

# --- migration from 1.x ------------------------------------------------------------------------
OLDKEY="${WORK}/home/.local/share/novrin/vpn/surfshark-key.conf"
OLDLIST="${WORK}/home/.cache/novrin/vpn/surfshark-servers.json"
OLDSINCE="${WORK}/run/novrin-vpn/surfshark-since"
old_1x() {  # old_1x [CHOICE]: a 1.x home: Surfshark's key, list and timer, its profiles and choices
    mkdir -p "${OLDKEY%/*}" "${OLDLIST%/*}" "${OLDSINCE%/*}"
    printf '[Interface]\nPrivateKey = %s\n' "${KEY}" > "${OLDKEY}"; echo '[]' > "${OLDLIST}"; echo 1 > "${OLDSINCE}"
    printf 'last_provider=surfshark\nlast_target=uk-lon\nsurfshark_auto=Germany – Berlin\nreconnect_last=off\nautoconnect_untrusted=on\n' > "${CONFF}"
    printf 'Surfshark uk-lon:wireguard\nSurfshark Auto:wireguard\nNovrin home:wireguard\nOffice:wireguard\n' > "${STATE}/nm-profiles"
    if [[ -n "${1:-}" ]]; then printf '%s\n' "$1" > "${CHOICE}"; else rm -f "${CHOICE}"; fi
    : > "${STATE}/nm-active"; : > "${LOG}"
}
old_1x $'provider=surfshark\ntarget=uk-lon'; out="$(run status 2>&1)"; rc=$?
[[ ${rc} -eq 0 && ! -e "${OLDKEY}" && ! -e "${OLDLIST}" && ! -e "${OLDSINCE}" ]] && grep -qxF "shred -u -- ${OLDKEY}" "${LOG}" \
    && ! grep -qF "${KEY}" <<< "${out}"
result "migration shreds 1.x's Surfshark key and deletes its server list and timer" $?
if [[ "$(sort "${CONFF}")" == $'autoconnect_untrusted=on\nconfig_version=2\nreconnect_last=off' ]]; then rc=0; else rc=1; fi
result "migration drops 1.x's provider choices, keeps reconnect_last and autoconnect_untrusted, sets config_version=2" "${rc}"
[[ "$(cat "${STATE}/nm-profiles")" == $'Novrin home:wireguard\nOffice:wireguard' ]] \
    && grep -qx 'nmcli connection delete id Surfshark uk-lon' "${LOG}" && grep -qx 'nmcli connection delete id Surfshark Auto' "${LOG}" \
    && [[ "$(grep -c '^nmcli connection delete' "${LOG}")" -eq 2 ]] && grep -qx 'profiles=1' <<< "${out}"
result "migration deletes the Surfshark NetworkManager profiles, and only those" $?
[[ ! -e "${CHOICE}" ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch autoconnect clear' "${LOG}"
result "migration clears a Surfshark open Wi-Fi choice" $?
old_1x $'provider=nordvpn\ntarget=United_Kingdom'; run profiles >/dev/null 2>&1
[[ ! -e "${CHOICE}" ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch autoconnect clear' "${LOG}"
result "migration clears a NordVPN open Wi-Fi choice" $?
old_1x 'profile=home'; run status >/dev/null 2>&1
[[ "$(cat "${CHOICE}")" == profile=home ]] && ! grep -q '^pkexec' "${LOG}"
result "migration keeps a 2.0 open Wi-Fi choice (profile=NAME) and asks for nothing" $?
old_1x $'provider=surfshark\ntarget=uk-lon'; echo config_version=2 >> "${CONFF}"; cp "${CONFF}" "${WORK}/conf.before"
run status >/dev/null 2>&1
[[ -e "${OLDKEY}" && -e "${OLDLIST}" && -e "${OLDSINCE}" && -e "${CHOICE}" ]] && cmp -s "${CONFF}" "${WORK}/conf.before" \
    && ! grep -qE '^(shred|pkexec|nmcli connection delete)' "${LOG}"
result "migration runs once: at config_version=2 nothing is deleted, dropped or asked" $?
rm -f "${OLDKEY}" "${OLDLIST}" "${OLDSINCE}" "${CHOICE}"
old_1x; touch "${STATE}/nm-delete-fail"; run status >/dev/null 2>&1; rc1=$?; v1="$(grep -c '^config_version=' "${CONFF}")"
rm -f "${STATE}/nm-delete-fail"; : > "${LOG}"; run status >/dev/null 2>&1
[[ ${rc1} -eq 0 && "${v1}" -eq 0 ]] && grep -qx 'config_version=2' "${CONFF}" && grep -qx 'nmcli connection delete id Surfshark Auto' "${LOG}" \
    && [[ "$(cat "${STATE}/nm-profiles")" == $'Novrin home:wireguard\nOffice:wireguard' ]]
result "migration is not marked done while the Surfshark profiles could not be deleted; the next run retries" $?
rm -f "${OLDKEY}" "${OLDLIST}" "${OLDSINCE}" "${CHOICE}"

# --- import ------------------------------------------------------------------------------------
fresh
printf '[Interface]\nAddress = 10.8.0.2/24\nDNS = 10.8.0.1\n' > "${WORK}/files/notwg.conf"
wgfile "${WORK}/files/home.conf" myhome.duckdns.org:51820
out="$(run import "${WORK}/files/notwg.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 1 ]] && grep -q 'not a WireGuard file' <<< "${out}" && ! grep -q 'connection import' "${LOG}"
result "import rejects a file that is not WireGuard, before NetworkManager sees it" $?
: > "${LOG}"; out="$(run import "${WORK}/files/home.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'Imported as "home".' <<< "${out}" && ! grep -qF "${KEY}" <<< "${out}" \
    && grep -q '^nmcli connection import type wireguard file .*/wgnv0\.conf$' "${LOG}" \
    && grep -qx 'nmcli connection modify 12345678-1234-1234-1234-123456789abc connection.id Novrin home connection.autoconnect no' "${LOG}" \
    && grep -q '^shred -u .*/wgnv0\.conf$' "${LOG}" && [[ -z "$(find "${WORK}/run" -name 'novrin-vpn-import.*')" ]] \
    && grep -qx 'Novrin home:wireguard' "${STATE}/nm-profiles"
result "import makes \"Novrin NAME\" (NAME from the file) on wgnv0, not started automatically, shreds its copy, never prints the key" $?
grep -qx 'AllowedIPs = 0.0.0.0/0, ::/0' "${STATE}/imported.conf" && grep -qxF "PrivateKey = ${KEY}" "${STATE}/imported.conf"
result "import adds ::/0 to AllowedIPs 0.0.0.0/0, so IPv6 goes into the tunnel too" $?
if [[ "$(cat "${LISTF}")" == "$(printf 'home\tmyhome.duckdns.org:51820')" ]]; then rc=0; else rc=1; fi
result "import records the profile's endpoint (no key) in the profile list" "${rc}"
wgfile "${WORK}/files/both.conf" 203.0.113.7:51821 '0.0.0.0/0, ::/0'; run import "${WORK}/files/both.conf" >/dev/null 2>&1
a1="$(grep '^AllowedIPs' "${STATE}/imported.conf")"
wgfile "${WORK}/files/split.conf" 203.0.113.7:51821 '10.8.0.0/24'; run import "${WORK}/files/split.conf" >/dev/null 2>&1
a2="$(grep '^AllowedIPs' "${STATE}/imported.conf")"
if [[ "${a1}" == 'AllowedIPs = 0.0.0.0/0, ::/0' && "${a2}" == 'AllowedIPs = 10.8.0.0/24' ]]; then rc=0; else rc=1; fi
result "import leaves AllowedIPs alone when ::/0 is there already, or for a split tunnel" "${rc}"
: > "${LOG}"; out="$(run import "${WORK}/files/home.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 1 ]] && grep -q 'A profile named home already exists' <<< "${out}" && ! grep -q 'connection import' "${LOG}"
result "import refuses a name that is already a profile, before NetworkManager sees the file" $?
ok=0; long="$(printf 'a%.0s' {1..49})"
for n in .x -x 'a b' 'a;b' '../x' 'x/y' "${long}"; do
    : > "${LOG}"; out="$(run import "${WORK}/files/home.conf" "${n}" 2>&1)"; rc=$?
    if [[ ${rc} -ne 1 ]] || ! grep -q 'A profile name is 1-48' <<< "${out}" || grep -q 'connection import' "${LOG}"; then
        echo "    name '${n}' was not refused"; ok=1
    fi
done
for f in .hidden -dash; do
    cp "${WORK}/files/home.conf" "${WORK}/files/${f}.conf"; : > "${LOG}"; out="$(run import "${WORK}/files/${f}.conf" 2>&1)"; rc=$?
    if [[ ${rc} -ne 1 ]] || ! grep -q 'A profile name is 1-48' <<< "${out}" || grep -q 'connection import' "${LOG}"; then
        echo "    file name '${f}.conf' was not refused"; ok=1
    fi
done
run import "${WORK}/files/home.conf" "${long%a}" >/dev/null 2>&1 || { echo "    a 48-character name was refused"; ok=1; }
run import "${WORK}/files/home.conf" '_cabin.v2-b' >/dev/null 2>&1 || { echo "    _cabin.v2-b was refused"; ok=1; }
result "import refuses a name that is not 1-48 of A-Z a-z 0-9 _ . - or starts with . or - (given, or from the file)" ${ok}
ok=0
for ep in myhome.duckdns.org myhome.duckdns.org:0 myhome.duckdns.org:65536 myhome.duckdns.org:08 'bad_name!:51820'; do
    wgfile "${WORK}/files/ep.conf" "${ep}"; : > "${LOG}"; run import "${WORK}/files/ep.conf" >/dev/null 2>&1; rc=$?
    if [[ ${rc} -ne 1 ]] || grep -q 'connection import' "${LOG}"; then echo "    endpoint '${ep}' was not refused"; ok=1; fi
done
result "import refuses an endpoint without a valid port (1-65535) or host" ${ok}
touch "${STATE}/nm-import-fail"; out="$(run import "${WORK}/files/home.conf" other 2>&1)"; rc=$?
[[ ${rc} -eq 1 ]] && ! grep -qF "${KEY}" <<< "${out}" && grep -qF '[hidden]' <<< "${out}"
result "a NetworkManager error that quotes the private key is shown with the key hidden (redact)" $?
rm -f "${STATE}/nm-import-fail"
fresh; : > "${KS_FLAG}"; run import "${WORK}/files/home.conf" >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch refresh' "${LOG}"
result "import with the kill switch on has the helper learn the new server (refresh)" $?
ks_off
fresh; : > "${LOG}"; out="$(run forget-file "${WORK}/files/notwg.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 1 && -e "${WORK}/files/notwg.conf" ]] && ! grep -q '^shred' "${LOG}"
result "forget-file refuses a file that is not WireGuard" $?
cp "${WORK}/files/home.conf" "${WORK}/files/del.conf"; out="$(run forget-file "${WORK}/files/del.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 0 && ! -e "${WORK}/files/del.conf" ]] && grep -qxF "shred -u -- ${WORK}/files/del.conf" "${LOG}"
result "forget-file shreds a WireGuard file" $?

# --- profiles and status -----------------------------------------------------------------------
fresh home cabin.v2; printf 'Office:wireguard\nWired:802-3-ethernet\n' >> "${STATE}/nm-profiles"
printf 'home\tmyhome.duckdns.org:51820\ncabin.v2\t203.0.113.7:51821\n' > "${LISTF}"
echo 'Novrin cabin.v2:wireguard:activated' > "${STATE}/nm-active"
if [[ "$(run profiles)" == "$(printf 'home\tmyhome.duckdns.org:51820\tinactive\ncabin.v2\t203.0.113.7:51821\tactive')" ]]; then rc=0; else rc=1; fi
result "profiles: NAME, endpoint and active|inactive, tab-separated, for Novrin profiles only" "${rc}"
: > "${STATE}/nm-active"; out="$(run status)"
[[ "$(cut -d= -f1 <<< "${out}" | paste -sd' ')" == 'state profile endpoint since killswitch autoconnect_untrusted reconnect_last profiles last_profile server_mode' ]] \
    && grep -qx 'state=disconnected' <<< "${out}" && grep -qx 'profile=' <<< "${out}" && grep -qx 'endpoint=' <<< "${out}" \
    && grep -qx 'killswitch=off' <<< "${out}" && grep -qx 'autoconnect_untrusted=off' <<< "${out}" \
    && grep -qx 'reconnect_last=on' <<< "${out}" && grep -qx 'profiles=2' <<< "${out}" && grep -qx 'server_mode=no' <<< "${out}"
result "status prints its ten keys in order; disconnected, two profiles, not a server" $?
echo 'Novrin home:wireguard:activating' > "${STATE}/nm-active"; out="$(run status)"
grep -qx 'state=connecting' <<< "${out}" && grep -qx 'profile=home' <<< "${out}" \
    && grep -qx 'endpoint=myhome.duckdns.org:51820' <<< "${out}" && grep -qx 'since=' <<< "${out}"
result "status: a profile coming up is connecting, with its name and endpoint" $?
printf 'config_version=2\nlast_profile=a;b\n' > "${CONFF}"; grep -qx 'last_profile=' <<< "$(run status)"
result "status: a stored last profile that is not a profile name is shown empty" $?
server_here; grep -qx 'server_mode=yes' <<< "$(run status)"; rc1=$?
rm -f "${WORK}/bin/novrin-server"; grep -qx 'server_mode=no' <<< "$(run status)"; rc2=$?
no_server; if [[ ${rc1} -eq 0 && ${rc2} -eq 0 ]]; then rc=0; else rc=1; fi
result "status: server_mode=yes on the server edition with Novrin Server installed, else no" "${rc}"

# --- connect -----------------------------------------------------------------------------------
UUID_HOME=11111111-2222-3333-4444-555555555555
setup_connect() {  # two profiles: home (a DuckDNS name) and cabin.v2 (an address); the lookup finds A
    fresh home cabin.v2; printf 'home\tmyhome.duckdns.org:51820\ncabin.v2\t203.0.113.7:51821\n' > "${LISTF}"
    rm -f "${NMDIR}"/*.nmconnection "${HOSTS}" "${STATE}/pkexec-deny"
    keyfile home.nmconnection 'Novrin home' "${UUID_HOME}" wgnv0 myhome.duckdns.org:51820
    keyfile cabin.nmconnection 'Novrin cabin.v2' 66666666-7777-8888-9999-000000000000 wgnv1 203.0.113.7:51821
    if [[ -n "${1:-}" ]]; then echo "$1" > "${STATE}/lookup-addr"; else rm -f "${STATE}/lookup-addr"; fi
}
ep_home() { sed -n 's/^endpoint=//p' "${NMDIR}/home.nmconnection"; }
up() { sed -n 's/^nmcli connection up id Novrin //p' "${LOG}"; }  # the profiles brought up
setup_connect 198.51.100.20; printf 'config_version=2\nlast_profile=cabin.v2\n' > "${CONFF}"
run connect >/dev/null; if [[ $? -eq 0 && "$(up)" == cabin.v2 ]]; then rc=0; else rc=1; fi
result "connect with no name brings up the last profile when reconnect_last is on (the default)" "${rc}"
setup_connect; printf 'config_version=2\nlast_profile=cabin.v2\nreconnect_last=off\n' > "${CONFF}"
run connect >/dev/null 2>&1; if [[ $? -eq 0 && "$(up)" == home ]]; then rc=0; else rc=1; fi
result "connect with no name and reconnect_last off brings up the first profile" "${rc}"
setup_connect; printf 'config_version=2\nlast_profile=gone\n' > "${CONFF}"
run connect >/dev/null 2>&1; if [[ $? -eq 0 && "$(up)" == home ]]; then rc=0; else rc=1; fi
result "connect with no name brings up the first profile when the last one is gone" "${rc}"
setup_connect; fresh cabin.v2; run connect >/dev/null; if [[ $? -eq 0 && "$(up)" == cabin.v2 ]]; then rc=0; else rc=1; fi
result "connect with no name brings up the only profile" "${rc}"
fresh; out="$(run connect 2>&1 >/dev/null)"; rc=$?
[[ ${rc} -eq 1 ]] && grep -q 'There is no profile yet' <<< "${out}" && ! grep -q 'connection up' "${LOG}"
result "connect with no profile at all exits 1 and says to import one (on stderr)" $?
setup_connect; ok=0
for n in gone -x '.x' 'a;b'; do
    : > "${LOG}"; out="$(run connect "${n}" 2>&1)"; rc=$?
    if [[ ${rc} -ne 1 ]] || ! grep -q 'There is no profile named' <<< "${out}" || grep -qE '^(nmcli connection (up|down)|pkexec)' "${LOG}"; then
        echo "    connect '${n}' was not refused"; ok=1
    fi
done
result "connect refuses a name that is not a profile, touching nothing" ${ok}
setup_connect 198.51.100.20; server_here; out="$(run connect home 2>&1)"; rc=$?; no_server
[[ ${rc} -eq 1 ]] && grep -q 'runs Novrin Server' <<< "${out}" && ! grep -qE '^(nmcli connection up|pkexec)' "${LOG}"
result "connect is refused on the machine that runs Novrin Server" $?
setup_connect 198.51.100.20; echo 'Novrin home:wireguard:activated' > "${STATE}/nm-active"
run connect cabin.v2 >/dev/null; rc=$?
[[ ${rc} -eq 0 && "$(cat "${STATE}/nm-active")" == 'Novrin cabin.v2:wireguard:activated' ]] \
    && before 'nmcli connection down id Novrin home' 'nmcli connection up id Novrin cabin.v2'
result "connect brings the other profile down first: one tunnel at a time" $?
read -r who when < "${WORK}/run/novrin-vpn/since"; out="$(run status)"
[[ "${who}" == cabin.v2 && "${when}" =~ ^[0-9]+$ ]] && grep -qx 'state=connected' <<< "${out}" && grep -qx 'profile=cabin.v2' <<< "${out}" \
    && grep -qx 'endpoint=203.0.113.7:51821' <<< "${out}" && grep -qx "since=${when}" <<< "${out}" && grep -qx 'last_profile=cabin.v2' <<< "${out}"
result "connect records since and last_profile; status shows the connected profile" $?
setup_connect; printf 'config_version=2\nautoconnect_untrusted=on\n' > "${CONFF}"; run connect cabin.v2 >/dev/null
[[ "$(cat "${CHOICE}")" == profile=cabin.v2 ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch autoconnect set cabin.v2' "${LOG}"
result "connect updates the open Wi-Fi choice when autoconnect-untrusted is on" $?
rm -f "${CHOICE}"
# The home server's address: looked up again at every connect of a profile that names it.
setup_connect 198.51.100.20; out="$(run connect home 2>&1)"; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 198.51.100.20:51820 ]] \
    && before 'pkexec /usr/libexec/novrin-vpn-killswitch refresh' 'nmcli connection up id Novrin home'
result "connect (kill switch off) has the helper look the server's name up and pin the address before bringing the tunnel up" $?
: > "${STATE}/nm-active"; echo 198.51.100.21 > "${STATE}/lookup-addr"; : > "${LOG}"; run connect home >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 198.51.100.21:51820 ]] && grep -qx 'lookup myhome.duckdns.org' "${LOG}"
result "connect looks the name up again the next time, though the keyfile now holds an address" $?
: > "${STATE}/nm-active"; rm -f "${STATE}/lookup-addr"; : > "${LOG}"; out="$(run connect home 2>&1)"; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 198.51.100.21:51820 && "$(up)" == home ]] \
    && grep -q 'could not look up myhome.duckdns.org; its last address stays' <<< "${out}"
result "a lookup that finds nothing: connect goes ahead with the last address and says so" $?
: > "${STATE}/nm-active"; : > "${LOG}"; run connect cabin.v2 >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 ]] && ! grep -q '^pkexec' "${LOG}" && [[ "$(up)" == cabin.v2 ]]
result "connect to a profile with an address (kill switch off) looks nothing up and asks nothing" $?
# A second user: their own list does not have the profile, the helper's list does.
setup_connect 198.51.100.20; helper refresh >/dev/null 2>&1; rm -f "${LISTF}"; echo 198.51.100.23 > "${STATE}/lookup-addr"
: > "${LOG}"; run connect home >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 198.51.100.23:51820 ]] && before 'pkexec /usr/libexec/novrin-vpn-killswitch refresh' 'nmcli connection up id Novrin home'
result "connect refreshes from the helper's list of server names, though this user never imported the profile" $?
setup_connect 198.51.100.20; touch "${STATE}/pkexec-deny"; out="$(run connect home 2>&1)"; rc=$?
[[ ${rc} -eq 0 && "$(up)" == home ]] && grep -q 'warning: your server.s address was not looked up again' <<< "${out}"
result "connect (kill switch off) still connects when the helper is refused, with a warning" $?
setup_connect 198.51.100.20; : > "${KS_FLAG}"; run connect cabin.v2 >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 198.51.100.20:51820 ]] && grep -qx 'ip daddr 198.51.100.20 udp dport 51820 accept comment "Novrin endpoint"' <<< "$(sed 's/^[[:space:]]*//' "${STATE}/nft-table")" \
    && before 'pkexec /usr/libexec/novrin-vpn-killswitch refresh' 'nmcli connection up id Novrin cabin.v2'
result "connect with the kill switch on refreshes (any profile): the table allows the address just found" $?
setup_connect 198.51.100.20; : > "${KS_FLAG}"; touch "${STATE}/pkexec-deny"; out="$(run connect home 2>&1)"; rc=$?
[[ ${rc} -eq 1 ]] && ! grep -q 'connection up' "${LOG}" && grep -q 'so the VPN cannot connect' <<< "${out}"
result "connect with the kill switch on refuses when the helper could not refresh" $?
rm -f "${STATE}/pkexec-deny"; ks_off

# --- remove and disconnect ---------------------------------------------------------------------
setup_connect; printf 'config_version=2\nlast_profile=home\n' > "${CONFF}"; out="$(run remove home)"; rc=$?
[[ ${rc} -eq 0 && "${out}" == 'Removed home.' && "$(cat "${STATE}/nm-profiles")" == 'Novrin cabin.v2:wireguard' ]] \
    && grep -qx 'nmcli connection delete id Novrin home' "${LOG}" \
    && [[ "$(cat "${LISTF}")" == "$(printf 'cabin.v2\t203.0.113.7:51821')" ]] && ! grep -q '^last_profile=' "${CONFF}"
result "remove deletes the profile, its endpoint, and last_profile when it was the last" $?
ok=0
for n in home gone -x 'a;b'; do
    : > "${LOG}"; out="$(run remove "${n}" 2>&1)"; rc=$?
    if [[ ${rc} -ne 1 ]] || ! grep -q 'There is no profile named' <<< "${out}" || grep -q 'connection delete' "${LOG}"; then
        echo "    remove '${n}' was not refused"; ok=1
    fi
done
result "remove refuses a name that is not a profile" ${ok}
setup_connect; : > "${KS_FLAG}"; run remove cabin.v2 >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch on' "${LOG}" && ! grep -q '203.0.113.7' "${STATE}/nft-table"
result "remove with the kill switch on re-renders the table without that server" $?
ks_off
setup_connect; printf 'Novrin home:wireguard:activated\nNovrin cabin.v2:wireguard:activated\n' > "${STATE}/nm-active"
mkdir -p "${WORK}/run/novrin-vpn"; echo 'home 1' > "${WORK}/run/novrin-vpn/since"; out="$(run disconnect)"; rc=$?
[[ ${rc} -eq 0 && "${out}" == Disconnected. && ! -s "${STATE}/nm-active" && ! -e "${WORK}/run/novrin-vpn/since" ]] \
    && grep -qx 'nmcli connection down id Novrin home' "${LOG}" && grep -qx 'nmcli connection down id Novrin cabin.v2' "${LOG}"
result "disconnect brings down every Novrin profile that is up" $?
if [[ "$(run disconnect)" == 'No VPN is connected.' ]]; then rc=0; else rc=1; fi; result "disconnect with nothing up says so" "${rc}"

# --- refresh (the helper) ----------------------------------------------------------------------
setup_connect 198.51.100.20; keyfile office.nmconnection Office 12121212-3434-5656-7878-909090909090 wg7 office.example.com:51820
helper refresh; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 198.51.100.20:51820 && "$(stat -c %a "${NMDIR}/home.nmconnection")" == 600 ]] \
    && grep -qxF "private-key=${KEY}" "${NMDIR}/home.nmconnection" && grep -qx 'nmcli connection reload' "${LOG}" \
    && [[ "$(cat "${HOSTS}")" == "$(printf '%s\tmyhome.duckdns.org:51820\t198.51.100.20:51820' "${UUID_HOME}")" ]]
result "refresh writes the address found into the keyfile (0600, key kept), keeps the name, reloads NetworkManager" $?
[[ "$(grep -c '^lookup ' "${LOG}")" -eq 1 ]] && grep -qx 'endpoint=office.example.com:51820' "${NMDIR}/office.nmconnection" \
    && grep -qx 'endpoint=203.0.113.7:51821' "${NMDIR}/cabin.nmconnection"
result "refresh looks up only Novrin profiles' names: not an address, not another WireGuard profile" $?
: > "${LOG}"; helper refresh && grep -qx 'lookup myhome.duckdns.org' "${LOG}" && ! grep -q 'connection reload' "${LOG}"
result "refresh with the same address changes nothing and does not reload NetworkManager" $?
ok=0
for bad in '' 'not-an-address' '2001:db8::1'; do
    if [[ -n "${bad}" ]]; then echo "${bad}" > "${STATE}/lookup-addr"; else rm -f "${STATE}/lookup-addr"; fi
    : > "${LOG}"; helper refresh 2>"${WORK}/refresh.err"; rc=$?
    if [[ ${rc} -ne 0 || "$(ep_home)" != 198.51.100.20:51820 ]] || grep -q 'connection reload' "${LOG}" \
        || ! grep -qx 'novrin-vpn-killswitch: could not look up myhome.duckdns.org; its last address stays' "${WORK}/refresh.err"; then
        echo "    lookup answer '${bad}' was not handled as a failed lookup"; ok=1
    fi
done
result "a failed lookup (nothing, or not an IPv4 address) keeps the last address and says so" ${ok}
echo 198.51.100.22 > "${STATE}/lookup-addr"; : > "${KS_FLAG}"; helper refresh; rc=$?
OUT="$(sed 's/^[[:space:]]*//' "${STATE}/nft-table")"
[[ ${rc} -eq 0 ]] && grep -qx 'ip daddr 198.51.100.22 udp dport 51820 accept comment "Novrin endpoint"' <<< "${OUT}" \
    && grep -qx 'ip daddr 203.0.113.7 udp dport 51821 accept comment "Novrin endpoint"' <<< "${OUT}" \
    && [[ "$(grep -c 'Novrin endpoint' <<< "${OUT}")" -eq 2 ]] && ! grep -qE '198\.51\.100\.20|duckdns|example\.com' <<< "${OUT}"
result "refresh with the kill switch on re-renders the table: only the new address, on the profile's own port" $?
printf 'nameserver 192.0.2.60\n' > "${RESOLVED}"; : > "${LOG}"; helper refresh; rc=$?
[[ ${rc} -eq 0 ]] && before "nft -f ${R}/run/novrin-vpn/killswitch.nft" 'lookup myhome.duckdns.org' \
    && grep -qF 'ip daddr { 192.0.2.60 } udp dport 53' "${STATE}/nft-table"
result "refresh with the kill switch on first lets the lookup reach the DNS servers of a new network" $?
: > "${LOG}"; helper refresh; rc=$?
[[ ${rc} -eq 0 && "$(grep -c '^nft -f' "${LOG}")" -eq 1 ]] && before 'lookup myhome.duckdns.org' "nft -f ${R}/run/novrin-vpn/killswitch.nft"
result "refresh with the same DNS servers loads the table once, after the lookup" $?
resolvers
ks_off
setup_connect 198.51.100.20; helper refresh; sed -i 's/^endpoint=.*/endpoint=203.0.113.99:51820/' "${NMDIR}/home.nmconnection"
: > "${LOG}"; helper refresh; rc=$?
[[ ${rc} -eq 0 && "$(ep_home)" == 203.0.113.99:51820 ]] && ! grep -q '^lookup ' "${LOG}" && ! grep -q "^${UUID_HOME}" "${HOSTS}"
result "refresh keeps an address the user wrote over the pinned one, and forgets the server's name" $?
setup_connect 198.51.100.20; helper refresh; printf '9999\tgone.duckdns.org:51820\t192.0.2.5:51820\n' >> "${HOSTS}"; helper refresh; rc=$?
if [[ ${rc} -eq 0 && "$(cat "${HOSTS}")" == "$(printf '%s\tmyhome.duckdns.org:51820\t198.51.100.20:51820' "${UUID_HOME}")" ]]; then rc=0; else rc=1; fi
result "refresh forgets the names of profiles that are gone" "${rc}"
mkdir -p "${WORK}/py"; cat > "${WORK}/py/python3" <<'BODY'; chmod +x "${WORK}/py/python3"  # logs, finds nothing
#!/usr/bin/bash
echo "python3 $*" >> "${CALLS}"; exit 1
BODY
lookup_fn="$(sed -n '/^lookup() {/,/^}/p' "${HELPER}")"
# shellcheck disable=SC2034  # ROOT, LOOKUP_PY and MARK are read by the helper's lookup function
try_lookup() {  # try_lookup ROOT: the helper's own lookup function, with NOVRIN_VPN_TEST_LOOKUP set
    ( PATH="${WORK}/py:${PATH}"; ROOT="$1"; LOOKUP_PY=the-lookup; MARK=0x004e5600; eval "${lookup_fn}"; lookup myhome.duckdns.org ) >/dev/null
}
: > "${LOG}"; try_lookup ""
[[ -n "${lookup_fn}" ]] && grep -qx 'python3 -I -c the-lookup myhome.duckdns.org 0x004e5600' "${LOG}" && ! grep -q '^lookup ' "${LOG}"
result "NOVRIN_VPN_TEST_LOOKUP is ignored without NOVRIN_VPN_TEST_ROOT: the marked lookup runs" $?
: > "${LOG}"; try_lookup "${R}"; grep -qx 'lookup myhome.duckdns.org' "${LOG}" && ! grep -q '^python3' "${LOG}"
result "NOVRIN_VPN_TEST_LOOKUP stands in for the network only under NOVRIN_VPN_TEST_ROOT" $?
# The helper's real lookup, unmarked, against a stand-in DNS server on 127.0.0.1 (a random port).
sed -n "/^read -r -d '' LOOKUP_PY <<'PY'\$/,/^PY\$/p" "${HELPER}" | sed '1d;$d' > "${WORK}/lookup.py"
python3 -I - "${WORK}/lookup.py" <<'PY'
import socket, struct, sys, threading
ns = {"__name__": "novrin_lookup"}
exec(open(sys.argv[1]).read(), ns)
def labels(n):
    return b"".join(bytes([len(p)]) + p.encode() for p in n.split(".")) + b"\0"
def rr(owner, typ, data):  # owner: bytes, already encoded (or a pointer)
    return owner + struct.pack(">HHIH", typ, 1, 60, len(data)) + data
A = socket.inet_aton
HOME = "myhome.duckdns.org"
# Each case: the replies to send, built from the query; the address the lookup must return.
def reply(q, rrs, flags=0x8180, qid=None, question=None):
    head = struct.pack(">6H", struct.unpack(">H", q[:2])[0] if qid is None else qid, flags, 1, len(rrs), 0, 0)
    return head + (question or q[12:]) + b"".join(rrs)
def chain(q):  # CNAME to edge.duckdns.org, its A record by a pointer into the CNAME's data
    question = labels("MYHOME.DuckDNS.org") + struct.pack(">HH", 1, 1)
    cname = rr(b"\xc0\x0c", 5, b"\x04edge\xc0\x13")  # 0x13: "duckdns" in the question
    at = 12 + len(question) + len(cname) - 7  # where the CNAME's data starts
    return [reply(q, [cname, rr(struct.pack(">H", 0xC000 | at), 1, A("198.51.100.77"))], question=question)]
good = [rr(b"\xc0\x0c", 1, A("198.51.100.77"))]
cases = [
    ("a CNAME chain with compressed names, the question in another case", chain, "198.51.100.77"),
    ("a plain A record", lambda q: [reply(q, good)], "198.51.100.77"),
    ("QR=0 (a query, not a reply)", lambda q: [reply(q, good, flags=0x0100)], None),
    ("RCODE 3 (NXDOMAIN)", lambda q: [reply(q, good, flags=0x8183)], None),
    ("RCODE 2 (SERVFAIL)", lambda q: [reply(q, good, flags=0x8182)], None),
    ("another name in the question", lambda q: [reply(q, good, question=labels("evilme.duckdns.org") + struct.pack(">HH", 1, 1))], None),
    ("another type in the question", lambda q: [reply(q, good, question=q[12:-4] + struct.pack(">HH", 28, 1))], None),
    ("an A record for another name", lambda q: [reply(q, [rr(labels("other.example.org"), 1, A("192.0.2.66"))])], None),
    ("a CNAME whose target has no A record", lambda q: [reply(q, [rr(b"\xc0\x0c", 5, b"\x04edge\xc0\x13"), rr(labels("other.example.org"), 1, A("192.0.2.66"))])], None),
    ("a CNAME pointing at itself (its data starts at len(q) + 12)", lambda q: [reply(q, [rr(b"\xc0\x0c", 5, struct.pack(">H", 0xC000 | (len(q) + 12)))])], None),
    ("another ID only", lambda q: [reply(q, good, qid=struct.unpack(">H", q[:2])[0] ^ 1)], None),
    ("another ID first, then the real reply", lambda q: [reply(q, [rr(b"\xc0\x0c", 1, A("192.0.2.66"))], qid=struct.unpack(">H", q[:2])[0] ^ 1), reply(q, good)], "198.51.100.77"),
]
srv = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
srv.bind(("127.0.0.1", 0))
current = []
def serve():
    while True:
        q, peer = srv.recvfrom(4096)
        for r in current[0](q):
            srv.sendto(r, peer)
threading.Thread(target=serve, daemon=True).start()
bad = 0
for what, make, want in cases:
    current[:] = [make]
    try:
        got = ns["ask"](HOME, "127.0.0.1", port=srv.getsockname()[1], timeout=0.5)
    except (OSError, IndexError, struct.error) as e:
        got = None if want is None else repr(e)
    if got != want:
        print(f"    {what}: got {got}, want {want}")
        bad = 1
sys.exit(bad)
PY
result "the lookup takes only a reply to its question: QR=1, RCODE 0, same name and type, A records along the CNAME chain" $?

# --- kill switch ruleset ----------------------------------------------------------------------
rm -f "${NMDIR}"/*.nmconnection "${HOSTS}"; fresh home six port cafe never
keyfile home.nmconnection 'Novrin home' "${UUID_HOME}" wgnv0 203.0.113.5:51820
keyfile six.nmconnection 'Novrin six' 22222222-2222-2222-2222-222222222222 wgnv1 '[2001:db8::1]:51820'
keyfile port.nmconnection 'Novrin port' 33333333-3333-3333-3333-333333333333 wgnv2 192.0.2.99:443
keyfile office.nmconnection Office 44444444-4444-4444-4444-444444444444 wg7 192.0.2.77:51820
keyfile x.nmconnection 'Novrin x' 55555555-5555-5555-5555-555555555555 wlp2s0 192.0.2.88:51820
keyfile cafe.nmconnection 'Novrin cafe' 66666666-6666-6666-6666-666666666666 wgnv3 '[cafe]:51820'
keyfile never.nmconnection 'Novrin never' 77777777-7777-7777-7777-777777777777 wgnv4 never.duckdns.org:51820
echo 'Novrin home:wireguard:activated' > "${STATE}/nm-active"
: > "${LOG}"; run killswitch on >/dev/null 2>"${WORK}/ks.err"; rc=$?
RULESET="${R}/run/novrin-vpn/killswitch.nft"
chain() {  # chain NAME: the rules of that chain in the rendered ruleset, without indentation
    awk -v c="$1" '$1 == "chain" && $2 == c { on = 1; next } on && $1 == "}" { exit } on { sub(/^[ \t]+/, ""); print }' "${RULESET}"
}
[[ ${rc} -eq 0 && -e "${KS_FLAG}" ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch on' "${LOG}" \
    && cmp -s "${RULESET}" "${STATE}/nft-table" && [[ "$(cat "${R}/run/novrin-vpn/state")" == loaded ]] \
    && grep -qx 'killswitch=on' <<< "$(run status)"
result "killswitch on goes through pkexec, loads the table, records it and sets the boot flag" $?
OUT="$(chain output)"; ok=0
for line in 'type filter hook output priority filter; policy drop;' \
    'oifname "lo" accept comment "loopback"' \
    'ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } accept comment "LAN"' \
    'ip6 daddr { fe80::/10, fc00::/7, ff02::/16 } accept comment "LAN"' \
    'oifname "tailscale0" accept comment "Tailscale"' \
    'oifname "waydroid0" accept comment "Waydroid"' \
    'oifname "wg*" accept comment "VPN tunnel"' 'oifname "tun*" accept comment "VPN tunnel"' \
    'ip daddr 203.0.113.5 udp dport 51820 accept comment "Novrin endpoint"' \
    'ip6 daddr 2001:db8::1 udp dport 51820 accept comment "Novrin endpoint"' \
    'ip daddr 192.0.2.99 udp dport 443 accept comment "Novrin endpoint"'; do
    grep -qxF -- "${line}" <<< "${OUT}" || { echo "    output chain lacks: ${line}"; ok=1; }
done
result "output chain drops by default and allows loopback, LAN, Tailscale, Waydroid, tunnels and endpoints" ${ok}
! grep -qi 'nordlynx\|nordvpn\|surfshark' "${RULESET}"
result "the ruleset has no NordVPN (nordlynx) or Surfshark rule" $?
! grep -qF 'wlp2s0' "${RULESET}" && ! grep -qF '192.0.2.88' "${RULESET}" && ! grep -qF '192.0.2.77' "${RULESET}" \
    && ! grep -qF 'wg7' "${RULESET}" && ! grep -q 'oifname "wgnv' "${RULESET}" && ! grep -qF "${KEY}" "${RULESET}" \
    && [[ "$(grep -c 'Novrin endpoint' "${RULESET}")" -eq 3 ]] \
    && ! grep 'Novrin endpoint' "${RULESET}" | grep -vqE '^\s+ip6? daddr [0-9a-f.:]+ udp dport [0-9]+ accept comment "Novrin endpoint"$'
result "endpoints: each Novrin profile's address on its own UDP port only; other devices and profiles open nothing, never a key" $?
! grep -qiE 'cafe|never\.duckdns' "${RULESET}" && grep -qF '([cafe]:51820) is not an address and port' "${WORK}/ks.err" \
    && grep -qF '(never.duckdns.org:51820) is not an address and port' "${WORK}/ks.err"
result "an endpoint that is a name, or not a strict IPv6 address ([cafe]), stays blocked" $?
dns="$(grep -n 'th dport { 53, 853 } drop comment "DNS outside the VPN"' <<< "${OUT}" | head -n 1 | cut -d: -f1)"
lan="$(grep -n 'accept comment "LAN"' <<< "${OUT}" | head -n 1 | cut -d: -f1)"
[[ -n "${dns}" && -n "${lan}" && "${dns}" -lt "${lan}" ]] \
    && grep -qxF 'ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } meta l4proto { tcp, udp } th dport { 53, 853 } drop comment "DNS outside the VPN"' <<< "${OUT}" \
    && grep -qxF 'ip6 daddr { fe80::/10, fc00::/7, ff02::/16 } meta l4proto { tcp, udp } th dport { 53, 853 } drop comment "DNS outside the VPN"' <<< "${OUT}" \
    && [[ "$(grep -n 'oifname "wg\*" accept' <<< "${OUT}" | cut -d: -f1)" -lt "${dns}" ]] \
    && grep -qxF 'ip daddr 127.0.0.53 udp dport 53 accept comment "local DNS resolver"' <<< "${OUT}"
result "DNS to the LAN is dropped before the LAN is allowed, after the tunnels; 127.0.0.53 still works" $?
mark="$(grep -nxF "meta mark 0x004e5600 ip daddr { 192.0.2.53, 192.0.2.54 } udp dport 53 accept comment \"the helper's lookup of the home server\"" <<< "${OUT}" | cut -d: -f1)"
[[ -n "${mark}" && "${mark}" -lt "${dns}" ]] && grep -qx 'MARK=0x004e5600 .*' "${HELPER}" \
    && [[ "$(grep -c 'dport 53 accept' <<< "${OUT}")" -eq 3 && "$(grep -c 'meta mark' <<< "${OUT}")" -eq 2 ]]
result "only the helper's marked lookup (mark 0x004e5600, UDP 53, to the servers systemd-resolved asks) may leave for DNS, besides 127.0.0.53" $?
rm -f "${RESOLVED}"; helper on >/dev/null 2>&1
grep -qxF "meta mark 0x004e5600 ip daddr { 192.0.2.99 } udp dport 53 accept comment \"the helper's lookup of the home server\"" <<< "$(chain output)"; rc=$?
printf 'nameserver 127.0.0.53\n' > "${R}/etc/resolv.conf"; helper on >/dev/null 2>&1
[[ ${rc} -eq 0 ]] && ! grep -q 'meta mark 0x004e5600' "${RULESET}" \
    && grep -qxF "# no upstream DNS server: the helper's lookup stays blocked" <<< "$(chain output)"
result "without systemd-resolved's list the lookup's rule names /etc/resolv.conf's servers; with only the stub there is none" $?
resolvers
FWD="$(chain forward)"; ok=0
[[ "$(sed -n 1p <<< "${FWD}")" == 'type filter hook forward priority filter; policy drop;' ]] || { echo "    forward chain does not drop by default"; ok=1; }
[[ "$(sed -n 2p <<< "${FWD}")" == 'ct state established,related accept comment "replies"' ]] || { echo "    forward chain does not let replies back first"; ok=1; }
for line in 'oifname "wg*" accept comment "routed through a VPN tunnel"' \
    'oifname "tun*" accept comment "routed through a VPN tunnel"' \
    'oifname "tailscale0" accept comment "routed to Tailscale"' \
    'ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } accept comment "routed to the LAN"' \
    'ip6 daddr { fe80::/10, fc00::/7, ff02::/16 } accept comment "routed to the LAN"'; do
    grep -qxF -- "${line}" <<< "${FWD}" || { echo "    forward chain lacks: ${line}"; ok=1; }
done
[[ "$(sed 1,2d <<< "${FWD}" | grep -cv '^\(oifname "\(wg\*\|tun\*\|tailscale0\)"\|ip6\? daddr { [^}]* }\) accept comment "routed ')" -eq 0 ]] \
    || { echo "    forward chain lets something out another way"; ok=1; }
result "forward chain: routed traffic (VMs, containers, Waydroid) leaves only through a tunnel, Tailscale or to the LAN" ${ok}
: > "${LOG}"; run killswitch off; rc=$?
[[ ${rc} -eq 0 && ! -e "${STATE}/nft-table" && ! -e "${KS_FLAG}" ]] \
    && grep -qx 'nft delete table inet novrin_killswitch' "${LOG}"
result "killswitch off removes the table and the boot flag" $?
helper restore; if [[ ! -e "${STATE}/nft-table" ]]; then rc=0; else rc=1; fi; result "restore does nothing without the boot flag" "${rc}"
: > "${KS_FLAG}"
helper restore 2>/dev/null && [[ -e "${STATE}/nft-table" ]]; result "restore loads the table when the boot flag is set" $?
helper off
touch "${STATE}/nft-refuse-endpoints"; helper on 2>"${WORK}/ks.err"; rc=$?
[[ ${rc} -eq 1 && -e "${STATE}/nft-table" && -e "${KS_FLAG}" ]] \
    && ! grep -q 'Novrin endpoint' "${STATE}/nft-table" && grep -q 'policy drop;' "${STATE}/nft-table" \
    && [[ "$(cat "${R}/run/novrin-vpn/state")" == fallback ]] && grep -q 'closed' "${WORK}/ks.err" \
    && grep -qx 'killswitch=on' <<< "$(run status)"
result "when nftables refuses the full rules, on loads the closed rules and records fallback" $?
rm -f "${STATE}/nft-table"; helper restore 2>/dev/null; rc=$?
[[ ${rc} -eq 1 && -e "${STATE}/nft-table" && "$(cat "${R}/run/novrin-vpn/state")" == fallback ]] && ! grep -q 'Novrin endpoint' "${STATE}/nft-table"
result "restore fails closed the same way" $?
touch "${STATE}/nft-refuse"; rm -f "${STATE}/nft-table"; helper restore 2>/dev/null; rc=$?
[[ ${rc} -eq 1 && "$(cat "${R}/run/novrin-vpn/state")" == off && -e "${KS_FLAG}" ]] \
    && grep -qx 'killswitch=off' <<< "$(run status)"
result "status says the kill switch is off when no table loaded, even with the boot flag set" $?
rm -f "${STATE}/nft-refuse" "${STATE}/nft-refuse-endpoints"; helper off

# --- polkit rule ------------------------------------------------------------------------------
node - "${RUNTIME}/polkit/49-novrin-vpn.rules" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
let rule;
const polkit = { addRule: f => { rule = f; }, Result: { YES: "yes", AUTH_ADMIN_KEEP: "auth_admin_keep" } };
new Function("polkit", src)(polkit);
const admin = { local: true, active: true, isInGroup: g => g === "wheel" };
const ask = (cmd, subject = admin, id = "org.novrin.vpn.manage") =>
    rule({ id, lookup: k => (k === "command_line" ? cmd : undefined) }, subject);
const X = "/usr/libexec/novrin-vpn-killswitch ";
const want = [
    ["on", "yes"], ["refresh", "yes"], ["autoconnect set home", "yes"], ["autoconnect set _cabin.v2-b", "yes"],
    ["autoconnect set " + "a".repeat(48), "yes"],
    ["off", "auth_admin_keep"], ["autoconnect clear", "auth_admin_keep"],
    ["restore", undefined], ["refresh now", undefined], ["refresh; off", undefined], ["autoconnect set", undefined],
    ["autoconnect set ", undefined], ["autoconnect set .x", undefined], ["autoconnect set -x", undefined],
    ["autoconnect set --help", undefined], ["autoconnect set a b", undefined], ["autoconnect set a;b", undefined],
    ["autoconnect set home;off", undefined], ["autoconnect set " + "a".repeat(49), undefined],
    ["autoconnect set nordvpn United_Kingdom", undefined], ["autoconnect set surfshark uk-lon", undefined],
    ["on now", undefined], ["off; on", undefined],
];
const bad = want.filter(([c, r]) => ask(X + c) !== r);
if (ask("/usr/bin/evil refresh") !== undefined) bad.push(["another program", "-"]);
for (const c of ["on", "refresh"]) {
    if (ask(X + c, { ...admin, active: false }) !== undefined) bad.push([c + " from an inactive session", "-"]);
    if (ask(X + c, { ...admin, local: false }) !== undefined) bad.push([c + " from a remote session", "-"]);
    if (ask(X + c, { ...admin, isInGroup: () => false }) !== undefined) bad.push([c + " by a non-administrator", "-"]);
}
if (ask(X + "refresh", admin, "org.other") !== undefined) bad.push(["another action", "-"]);
bad.forEach(([c, r]) => console.log(`    ${c}: ${ask(X + c)}, want ${r}`));
process.exit(bad.length ? 1 : 0);
JS
result "polkit: no password for on, refresh and autoconnect set NAME; off and autoconnect clear ask; nothing else" $?
grep -q '<action id="org.novrin.vpn.manage">' "${RUNTIME}/polkit/org.novrin.vpn.policy" \
    && grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/novrin-vpn-killswitch</annotate>' "${RUNTIME}/polkit/org.novrin.vpn.policy"
result "polkit action org.novrin.vpn.manage runs only the kill switch helper" $?
python3 - "${RUNTIME}/polkit/org.novrin.vpn.policy" <<'PY'
import sys, xml.etree.ElementTree as ET
acts = {a.get("id"): a for a in ET.parse(sys.argv[1]).getroot().iter("action")}
r = acts.get("org.novrin.vpn.refresh")
ok = r is not None
if ok:
    notes = {n.get("key"): n.text for n in r.iter("annotate")}
    d = {c.tag: c.text for c in r.find("defaults")}
    ok = (notes.get("org.freedesktop.policykit.exec.path") == "/usr/libexec/novrin-vpn-killswitch"
          and notes.get("org.freedesktop.policykit.exec.argv1") == "refresh"
          and d == {"allow_any": "no", "allow_inactive": "no", "allow_active": "yes"})
m = acts.get("org.novrin.vpn.manage")
ok = ok and m is not None and "org.freedesktop.policykit.exec.argv1" not in {n.get("key") for n in m.iter("annotate")}
sys.exit(0 if ok else 1)
PY
result "polkit: refresh has its own action, no password for anyone at the machine, nothing remote or inactive" $?

# --- helper: open Wi-Fi choice and arguments --------------------------------------------------
helper autoconnect set _cabin.v2-b; rc1=$?
[[ ${rc1} -eq 0 && "$(cat "${CHOICE}")" == profile=_cabin.v2-b && "$(stat -c %a "${CHOICE}")" == 644 ]] \
    && helper autoconnect set "$(printf 'a%.0s' {1..48})" && helper autoconnect clear && [[ ! -e "${CHOICE}" ]]
result "helper autoconnect set NAME saves profile=NAME (0644); clear removes it" $?
all2=0; helper autoconnect set home
for args in "" "bogus" "on now" "refresh now" "autoconnect" "autoconnect set" "autoconnect set a b" \
            "autoconnect set a;b" "autoconnect clear now" "autoconnect set --help" "autoconnect set -x" \
            "autoconnect set .x" "autoconnect set $(printf 'a%.0s' {1..49})" "autoconnect set nordvpn United_Kingdom"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    helper ${args} >/dev/null 2>&1; [[ $? -eq 2 ]] || { echo "  helper '${args}' did not exit 2"; all2=1; }
done
[[ "$(cat "${CHOICE}")" == profile=home ]] || { echo "  a refused command changed the choice"; all2=1; }
result "the helper refuses unknown commands and profile names with exit 2, changing nothing" ${all2}
helper autoconnect clear

# --- open Wi-Fi dispatcher ---------------------------------------------------------------------
dispatch() { CONNECTION_UUID="$1" bash "${DISPATCHER}" wlp2s0 "$2"; }
change() { CONNECTIVITY_STATE="$1" bash "${DISPATCHER}" "" connectivity-change; }
PENDING="${R}/run/novrin-vpn/autoconnect-pending"
# The dispatcher runs the helper as /usr/libexec/novrin-vpn-killswitch, here under the test root.
mkdir -p "${R}/usr/libexec"; cat > "${R}/usr/libexec/novrin-vpn-killswitch" <<'BODY'; chmod +x "${R}/usr/libexec/novrin-vpn-killswitch"
#!/usr/bin/bash
echo "novrin-vpn-killswitch $*" >> "${CALLS}"
exec bash "${HELPER_SRC}" "$@"
BODY
as_root() { ! grep -qE '^(runuser|pkexec|novrin-vpn) ' "${LOG}"; }  # the dispatcher did the work itself
printf 'connection.type:802-11-wireless\n802-11-wireless-security.key-mgmt:\n' > "${STATE}/nm-conn-u-open"
printf 'connection.type:802-11-wireless\n802-11-wireless-security.key-mgmt:owe\n' > "${STATE}/nm-conn-u-owe"
printf 'connection.type:802-11-wireless\n802-11-wireless-security.key-mgmt:wpa-psk\n' > "${STATE}/nm-conn-u-wpa"
printf 'connection.type:802-3-ethernet\n' > "${STATE}/nm-conn-u-eth"
echo 3 > "${STATE}/seat0"; printf 'Name=alice\nUser=1000\nClass=user\n' > "${STATE}/session"
dreset() {  # profiles home and cabin.v2, none up, full connectivity, nothing waiting, kill switch off
    setup_connect 198.51.100.20; echo full > "${STATE}/nm-connectivity"; rm -f "${PENDING}"; ks_off; : > "${LOG}"
}
connects() { grep -q '^nmcli connection up' "${LOG}"; }
ups() { grep -c '^nmcli connection up id Novrin home$' "${LOG}"; }
helper autoconnect set cabin.v2; dreset; dispatch u-open up
[[ "$(up)" == cabin.v2 ]] && before 'novrin-vpn-killswitch refresh' 'nmcli connection up id Novrin cabin.v2' && as_root
result "dispatcher connects the chosen profile (profile=NAME) on open Wi-Fi as root: the helper's refresh, then nmcli up; no runuser, no pkexec" $?
dreset; dispatch u-owe up; if [[ "$(up)" == cabin.v2 ]]; then rc=0; else rc=1; fi
result "dispatcher connects on Enhanced Open (OWE) Wi-Fi" "${rc}"
dreset; dispatch u-wpa up; ! connects; result "dispatcher does nothing on WPA Wi-Fi" $?
dreset; dispatch u-eth up; ! connects; result "dispatcher does nothing on a wired network" $?
dreset; dispatch u-open down; ! connects; result "dispatcher ignores events other than up" $?
dreset; echo 'Novrin home:wireguard:activated' > "${STATE}/nm-active"; dispatch u-open up
! connects && ! grep -q '^runuser' "${LOG}"
result "dispatcher does nothing when a Novrin profile is already up" $?
ok=0
for bad in 'a;b' '-x' '.x' 'cabin.v2 x' "$(printf 'a%.0s' {1..49})"; do
    echo "profile=${bad}" > "${CHOICE}"; dreset; dispatch u-open up
    if connects || grep -q '^runuser' "${LOG}"; then echo "    profile=${bad} was used"; ok=1; fi
done
result "dispatcher refuses a profile name it cannot trust" ${ok}
helper autoconnect clear; dreset; dispatch u-open up; ! connects && ! grep -q '^runuser' "${LOG}"
result "dispatcher does nothing when no choice is saved" $?
helper autoconnect set home; dreset; dispatch u-wpa up
[[ "$(grep -c '^nmcli -g ' "${LOG}")" -eq 2 ]] && ! grep -E '^nmcli ' "${LOG}" | grep -vqE '^nmcli -g [^ ,]+ connection show u-wpa$'
result "dispatcher reads one property per nmcli -g call, never the full terse output" $?
dreset; server_here; dispatch u-open up; no_server; ! connects && ! grep -qE '^(runuser|nmcli)' "${LOG}"
result "dispatcher does nothing on the machine that runs Novrin Server" $?
ok=0
for s in 'Name=sddm\nUser=975\nClass=greeter' 'Name=alice;x\nUser=1000\nClass=user' 'Name=root\nUser=0\nClass=user' ''; do
    printf '%b\n' "${s}" > "${STATE}/session"; dreset; dispatch u-open up
    if connects || grep -q '^runuser' "${LOG}"; then echo "    session '${s}' was used"; ok=1; fi
done
printf 'Name=alice\nUser=1000\nClass=user\n' > "${STATE}/session"
result "dispatcher does nothing without a user at the machine (login screen, odd name, root, no session)" ${ok}
# 2.0's upgrade leaves the choice with no profile=: the user's default profile, if their setting is on.
: > "${CHOICE}"; dreset; printf 'config_version=2\nautoconnect_untrusted=on\nlast_profile=cabin.v2\n' > "${CONFF}"; dispatch u-open up
[[ "$(up)" == cabin.v2 ]] && as_root
result "dispatcher with no profile= set connects the user's default profile, read from their vpn.conf" $?
dreset; printf 'config_version=2\nautoconnect_untrusted=on\nlast_profile=cabin.v2\nreconnect_last=off\n' > "${CONFF}"; dispatch u-open up
[[ "$(up)" == home ]] && as_root
result "dispatcher with no profile= set and reconnect_last off connects the first profile" $?
dreset; printf 'autoconnect_untrusted=on\nlast_profile=cabin.v2\n' > "${WORK}/other.conf"; mv "${CONFF}" "${CONFF}.real"
ln -s "${WORK}/other.conf" "${CONFF}"; dispatch u-open up; rm -f "${CONFF}"; mv "${CONFF}.real" "${CONFF}"; ! connects
result "dispatcher does not follow a symlinked vpn.conf" $?
dreset; printf 'config_version=2\nlast_profile=cabin.v2\n' > "${CONFF}"; dispatch u-open up
! connects && as_root
result "dispatcher with no profile= set and autoconnect_untrusted off connects nothing" $?
helper autoconnect set home; dreset; dispatch u-open up
[[ "$(up)" == home && "$(ep_home)" == 198.51.100.20:51820 ]] \
    && before 'novrin-vpn-killswitch refresh' 'nmcli connection up id Novrin home' && as_root
result "dispatcher has the helper (run directly, as root) look the home server's name up again before nmcli up" $?
# The hotel case: an open Wi-Fi network with a captive portal.
dreset; echo portal > "${STATE}/nm-connectivity"; dispatch u-open up
! connects && grep -qx 'nmcli networking connectivity check' "${LOG}" && [[ "$(cat "${PENDING}")" == u-open ]]
result "captive portal: no VPN connect while NetworkManager reports portal" $?
dreset; echo limited > "${STATE}/nm-connectivity"; dispatch u-open up; ! connects
result "limited connectivity: no VPN connect" $?
dreset; dispatch u-open up; if [[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]]; then rc=0; else rc=1; fi
result "full connectivity: the VPN connects on up" "${rc}"
dreset; echo portal > "${STATE}/nm-connectivity"; dispatch u-open up; change PORTAL; change LIMITED; n0="$(ups)"
change FULL; n1="$(ups)"; : > "${STATE}/nm-active"; change FULL; change FULL; n2="$(ups)"
if [[ "${n0}" -eq 0 && "${n1}" -eq 1 && "${n2}" -eq 1 && ! -e "${PENDING}" ]]; then rc=0; else rc=1; fi
result "portal, then a change to FULL: the VPN connects once (later FULL changes connect nothing)" "${rc}"
dreset; change FULL; ! connects; result "a change to FULL without a waiting network connects nothing" $?
dreset; echo portal > "${STATE}/nm-connectivity"; dispatch u-open up; CONNECTION_UUID=u-open bash "${DISPATCHER}" wlp2s0 down
change FULL; ! connects && [[ ! -e "${PENDING}" ]]
result "the waiting network went down before FULL: nothing connects" $?
dreset; echo portal > "${STATE}/nm-connectivity"; dispatch u-wpa up; change FULL; ! connects && [[ ! -e "${PENDING}" ]]
result "WPA Wi-Fi behind a portal: nothing waits, nothing connects" $?
dreset; echo unknown > "${STATE}/nm-connectivity"; dispatch u-open up; if [[ "$(ups)" -eq 1 ]]; then rc=0; else rc=1; fi
result "connectivity checking off (unknown): the VPN connects on up" "${rc}"
# Kill switch on: the VPN connects on up whatever the connectivity; the check is not even asked.
dreset; echo portal > "${STATE}/nm-connectivity"; : > "${KS_FLAG}"; dispatch u-open up
[[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]] && ! grep -q '^nmcli networking' "${LOG}"
result "kill switch on (boot flag): connects on up behind a portal" $?
dreset; echo portal > "${STATE}/nm-connectivity"; touch "${STATE}/nft-table"; dispatch u-open up
[[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]] && ! grep -q '^nmcli networking' "${LOG}"
result "kill switch on (nftables table loaded): connects on up behind a portal" $?
dreset; helper autoconnect clear

# --- on the server PC (novrin-server vpn ...) --------------------------------------------------
srv() {  # srv: the server edition with a Novrin Server stand-in that follows Release 37's contract
    mkdir -p "${EDITION%/*}"; echo server > "${EDITION}"; : > "${LOG}"; rm -f "${WORK}/run/novrin-vpn"/qr-*.png
    fake novrin-server <<'BODY'
case "$2" in
    status) printf 'enabled=yes\nport=51820\nendpoint=myhome.duckdns.org:51820\ndevices=2\npeer.phone.key=c2VjcmV0\nfuture=1\n' ;;
    add-device)
        [[ -e "${STATE}/srv-fail" ]] && { echo "$(cat "${STATE}/srv-fail")" >&2; exit 1; }
        d="${HOME}/.local/share/novrin-server/wireguard"; mkdir -p "${d}"
        (umask 077; printf '[Interface]\nPrivateKey = %s\n' "${KEY}" > "${d}/$3.conf")
        echo "conf=${d}/$3.conf" ;;
esac
BODY
}
fake qrencode <<'BODY'
[[ -e "${STATE}/qr-fail" ]] && exit 1
echo "PNG of $(cat "$6")" > "$4"
BODY
export KEY
srv; out="$(run server status)"; rc=$?
if [[ ${rc} -eq 0 && "${out}" == "$(printf 'enabled=yes\nport=51820\nendpoint=myhome.duckdns.org:51820\ndevices=2')" ]]; then rc=0; else rc=1; fi
result "server status passes through enabled, port, endpoint and devices only" "${rc}"
srv; out="$(run server add-device phone_1.a 2>"${WORK}/err")"; rc=$?
conf="${WORK}/home/.local/share/novrin-server/wireguard/phone_1.a.conf"; png="${WORK}/run/novrin-vpn/qr-phone_1.a.png"
[[ ${rc} -eq 0 && "${out}" == "$(printf 'conf=%s\nqr=%s' "${conf}" "${png}")" && ! -s "${WORK}/err" ]] \
    && grep -qx "qrencode -t PNG -o ${png} -r ${conf}" "${LOG}" && grep -qx 'novrin-server vpn add-device phone_1.a' "${LOG}" \
    && ! grep -qF "${KEY}" <<< "${out}"
result "server add-device runs Novrin Server, renders the QR code and prints conf= and qr= (no key)" $?
if [[ "$(stat -c %a "${png}")" == 600 && "$(stat -c %a "${WORK}/run/novrin-vpn")" == 700 ]]; then rc=0; else rc=1; fi
result "server add-device: the QR code is 0600 in a 0700 folder (it holds the private key)" "${rc}"
srv; echo 'device phone exists' > "${STATE}/srv-fail"; out="$(run server add-device phone 2>&1)"; rc=$?; rm -f "${STATE}/srv-fail"
[[ ${rc} -eq 1 && "${out}" == 'device phone exists' ]] && ! grep -q '^qrencode' "${LOG}"
result "server add-device passes Novrin Server's error line through and makes no QR code" $?
srv; touch "${STATE}/qr-fail"; out="$(run server add-device phone 2>&1)"; rc=$?; rm -f "${STATE}/qr-fail"
[[ ${rc} -eq 1 ]] && grep -q '^conf=' <<< "${out}" && ! grep -q '^qr=' <<< "${out}" && grep -q 'Could not make the QR code' <<< "${out}"
result "server add-device: a QR code that cannot be made is an error; the file is still named" $?
srv; ok=0
for n in '' '-x' '.x' 'a;b' 'a b' "$(printf 'a%.0s' {1..33})"; do
    if run server add-device "${n}" >/dev/null 2>&1; then echo "    '${n}' was accepted"; ok=1; fi
done
grep -q '^novrin-server vpn add-device' "${LOG}" && ok=1
result "server add-device refuses a device name Novrin Server would not take, asking it nothing" ${ok}
no_server; ok=0
for args in "status" "add-device phone"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    out="$(run server ${args} 2>&1)"; rc=$?
    if [[ ${rc} -ne 1 ]] || ! grep -q 'does not run Novrin Server' <<< "${out}"; then echo "    'server ${args}' ran"; ok=1; fi
done
result "server status and add-device refuse when this computer does not run Novrin Server" ${ok}
mkdir -p "${WORK}/run/novrin-vpn"; touch "${WORK}/run/novrin-vpn/qr-a.png" "${WORK}/run/novrin-vpn/qr-b.png" "${WORK}/run/novrin-vpn/since"
run server forget-qr; rc=$?
[[ ${rc} -eq 0 && -e "${WORK}/run/novrin-vpn/since" ]] && ! ls "${WORK}/run/novrin-vpn"/qr-*.png >/dev/null 2>&1
result "server forget-qr deletes the QR codes, nothing else" $?
ok=0
for args in "server" "server bogus" "server status now" "server add-device" "server add-device a b" "server forget-qr now"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    run ${args} >/dev/null 2>&1; [[ $? -eq 2 ]] || { echo "    '${args}' did not exit 2"; ok=1; }
done
result "server refuses unknown commands and wrong arguments (exit 2)" ${ok}

# --- boot unit ---------------------------------------------------------------------------------
U="${RUNTIME}/systemd/novrin-vpn-killswitch.service"; ok=0
for line in Type=oneshot RemainAfterExit=yes 'ExecStart=/usr/libexec/novrin-vpn-killswitch restore' \
    ConditionPathExists=/etc/novrin/vpn/killswitch-on DefaultDependencies=no After=local-fs.target \
    Before=network-pre.target Wants=network-pre.target WantedBy=multi-user.target; do
    grep -qxF "${line}" "${U}" || { echo "    unit lacks ${line}"; ok=1; }
done
result "the boot unit puts the table back before the network starts, only when the flag is set" ${ok}

# --- reconnect to my last profile --------------------------------------------------------------
fresh; s0="$(run status)"; run reconnect-last off; rc1=$?; s1="$(run status)"; c1="$(grep -v '^config_version=' "${CONFF}")"
run reconnect-last on; rc2=$?; s2="$(run status)"
[[ ${rc1} -eq 0 && ${rc2} -eq 0 && "${c1}" == reconnect_last=off ]] && grep -qx 'reconnect_last=on' <<< "${s0}" \
    && grep -qx 'reconnect_last=off' <<< "${s1}" && grep -qx 'reconnect_last=on' <<< "${s2}" && grep -qx 'reconnect_last=on' "${CONFF}"
result "reconnect-last off|on saves reconnect_last in vpn.conf; status shows it, on when unset" $?
cp "${CONFF}" "${WORK}/conf.before"; ok=0
for args in "reconnect-last" "reconnect-last maybe" "reconnect-last on now" "reconnect-last ON"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    run ${args} >/dev/null 2>&1; [[ $? -eq 2 ]] || { echo "    '${args}' did not exit 2"; ok=1; }
done
cmp -s "${CONFF}" "${WORK}/conf.before" || ok=1
result "reconnect-last refuses anything but on or off (exit 2) and changes nothing" ${ok}

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
