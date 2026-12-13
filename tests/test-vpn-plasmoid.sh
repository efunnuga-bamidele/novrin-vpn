#!/usr/bin/env bash
# Static checks for the Novrin VPN tray plasmoid (org.novrin.vpn): its metadata, the only commands
# it runs (the novrin-vpn contract), the tray icon's state colours, the private-key and remove
# confirmations, polling only while open, the wording, theme colours and its desktop entry.
# qmllint when present. How the OS image installs and places it (build.sh, panel layouts, the KWin
# window rule) is checked in the OS repository (docs/os-side-checks.md).
# Usage: bash tests/test-vpn-plasmoid.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../linux"
PLASMOID="${RUNTIME}/plasmoid/org.novrin.vpn"
UI="${PLASMOID}/contents/ui"
DESKTOP="${RUNTIME}/applications/org.novrin.vpn.desktop"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

python3 - "${PLASMOID}/metadata.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
ok = (m["KPlugin"]["Id"] == "org.novrin.vpn" and m.get("X-Plasma-NotificationArea") == "true"
      and m.get("KPackageStructure") == "Plasma/Applet" and m["KPlugin"]["Icon"] == "network-vpn-symbolic"
      and m["KPlugin"]["Name"] == "Novrin VPN" and m["KPlugin"].get("EnabledByDefault") is True)
sys.exit(0 if ok else 1)
PY
result "metadata: id org.novrin.vpn, a system tray entry with the VPN icon" $?

# Commands: run() is called only by vpn(), which prefixes exactly novrin-vpn, and by openWindow(),
# which opens this plasmoid in its own window (the popup's Open Novrin VPN); every call of vpn()
# is a command line of the novrin-vpn contract (COUNTRY, PROFILE, FILE: the values chosen), and
# every command of the contract the view needs is used.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
CONTRACT = {
    ("status",), ("providers",), ("countries", "nordvpn"), ("countries", "surfshark"),
    ("connect", "nordvpn"), ("connect", "nordvpn", "COUNTRY"), ("connect", "surfshark", "PROFILE"),
    ("disconnect",), ("surfshark", "import", "FILE"), ("surfshark", "forget-file", "FILE"),
    ("surfshark", "remove", "PROFILE"), ("open-app", "nordvpn"), ("open-app", "surfshark"),
    ("killswitch", "on"), ("killswitch", "off"), ("autoconnect-untrusted", "on"), ("autoconnect-untrusted", "off"),
}
VARS = {"country": "COUNTRY", "profile": "PROFILE", "file": "FILE"}
src = "\n".join(f.read_text(encoding="utf-8") for f in sorted(pathlib.Path(sys.argv[1]).glob("*.qml")))
bad = []
if 'function vpn(args, done) { run(["novrin-vpn"].concat(args), done); }' not in src: bad.append("wrapper vpn changed")
if 'function openWindow() { run(["plasmawindowed", "org.novrin.vpn"], () => {}); }' not in src: bad.append("openWindow changed")
if len(re.findall(r"(?<!function )\brun\(", src)) != 2: bad.append("run( used outside the vpn wrapper and openWindow")
if len(re.findall(r"\bconnectSource\(", src)) != 1: bad.append("connectSource used outside run()")
used = set()
for m in re.finditer(r"\bvpn\(\[([^\]]*)\]", src):
    args = tuple(VARS.get(a.strip(), a.strip().strip('"')) for a in m.group(1).split(","))
    used.add(args)
    if args not in CONTRACT: bad.append(f"not in the contract: novrin-vpn {' '.join(args)}")
if re.search(r"(?<![\w-])vpn\((?!\[|args)", src): bad.append("vpn() called without a literal list")
for missing in sorted(CONTRACT - used): bad.append(f"never used: novrin-vpn {' '.join(missing)}")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "commands: only novrin-vpn (and plasmawindowed org.novrin.vpn), every command line from its contract, all of the contract used" $?

# Tray icon colours, evaluated: positive connected, neutral connecting, negative when the kill
# switch is on and the VPN down, the plain text colour when simply disconnected.
node - "${UI}/main.qml" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const body = src.match(/function iconColor\(state, killswitch\) \{[\s\S]*?\n    \}/)[0];
const Kirigami = { Theme: { textColor: "text", positiveTextColor: "positive", neutralTextColor: "neutral", negativeTextColor: "negative" } };
const iconColor = new Function("Kirigami", body + "; return iconColor;")(Kirigami);
const want = [["connected", "off", "positive"], ["connected", "on", "positive"], ["connecting", "off", "neutral"],
              ["connecting", "on", "neutral"], ["disconnected", "off", "text"], ["disconnected", "on", "negative"],
              ["disconnected", undefined, "text"]];
const bad = want.filter(([s, k, c]) => iconColor(s, k) !== c);
bad.forEach(([s, k, c]) => console.log(`    ${s}/${k}: ${iconColor(s, k)}, want ${c}`));
process.exit(bad.length ? 1 : 0);
JS
result "icon tint: positive connected, neutral connecting, negative blocked by the kill switch, plain off" $?
grep -q 'isMask: true' "${UI}/main.qml" && grep -q 'color: root.iconColor(root.vpnState, root.vpnStatus.killswitch)' "${UI}/main.qml" \
    && grep -q 'source: root.vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"' "${UI}/main.qml" \
    && grep -q 'readonly property bool blocked: vpnState === "disconnected" && vpnStatus.killswitch === "on"' "${UI}/main.qml"
result "the tray icon is a mask tinted by the connection state and the kill switch" $?

# Deleting the downloaded config and removing a Surfshark location start only from their dialogs.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
def block_after(src, start):
    i = src.index("{", start); depth = 0
    for j in range(i, len(src)):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        if depth == 0: return i, j
def accepted(src, dialog):
    m = re.search(r"\bid:\s*%s\b" % dialog, src)
    if not m: return None
    head = src.rfind("Kirigami.PromptDialog {", 0, m.start())
    d0, d1 = block_after(src, head)
    acc = src.find("onAccepted:", d0, d1)
    return src[d0:d1] if acc >= 0 else None
main = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
ok = True
forget, remove = accepted(full, "confirmForget"), accepted(full, "confirmRemove")
ok &= bool(forget) and "view.store.forgetFile(confirmForget.file)" in forget and full.count("forgetFile(") == 1
ok &= 'title: i18n("Delete the downloaded file?")' in forget and 'subtitle: i18n("It contains your private key.")' in forget
ok &= 'text: i18n("Delete")' in forget
ok &= "forgetFile(" not in main.replace("function forgetFile(", "")
ok &= re.search(r'function forgetFile\(file\) \{[^}]*"surfshark", "forget-file", file', main) is not None
ok &= main.count('"surfshark", "forget-file"') == 1
# The question is asked after a successful import only.
ok &= "if (answer.code === 0) root.imported(file);" in main and "confirmForget.open();" in full
ok &= bool(remove) and "view.store.removeProfile(confirmRemove.profile)" in remove and full.count("removeProfile(") == 1
ok &= 'title: i18n("Remove %1?", confirmRemove.profile)' in remove and 'text: i18n("Remove")' in remove
ok &= "removeProfile(" not in main.replace("function removeProfile(", "")
ok &= re.search(r'function removeProfile\(profile\) \{[^}]*"surfshark", "remove", profile', main) is not None
ok &= main.count('"surfshark", "remove"') == 1
sys.exit(0 if ok else 1)
PY
result "confirmations: private-key delete prompt after import, and remove, run only from their dialogs" $?

# Polling: status every 5 s while open and connecting, otherwise every 30 s while open; a full
# read when it opens; one status read at load; the counter's clock timer runs no command.
python3 - "${UI}/main.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
timers = re.findall(r"Timer \{(.*?)\n    \}", src, re.S)
poll = [t for t in timers if "refresh" in t]
ok = (len(timers) == 2 and len(poll) == 1
      and 'interval: root.vpnState === "connecting" ? 5 * 1000 : 30 * 1000' in poll[0]
      and "running: root.viewOpen" in poll[0]
      and all("vpn(" not in t and "refresh" not in t and "running: root.viewOpen &&" in t for t in timers if t is not poll[0])
      and "readonly property bool viewOpen: expanded || windowed" in src
      and "onExpandedChanged: if (root.expanded) refreshAll()" in src
      and "Component.onCompleted: refreshStatus()" in src)
sys.exit(0 if ok else 1)
PY
result "polling: 5 s connecting, 30 s otherwise, only while open; one read at load" $?

# Every root.NAME = assignment in main.qml names a property the plasmoid has (an assignment to a
# missing one throws, and the status read stopped there).
python3 - "${UI}/main.qml" <<'PY2'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
props = set(re.findall(r"\bproperty\s+[\w.]+\s+(\w+)", src)) | {"expanded"}
bad = sorted({m.group(1) for m in re.finditer(r"\broot\.(\w+)\s*=(?!=)", src)} - props)
for b in bad: print("    root." + b + " is not a property")
sys.exit(0 if not bad else 1)
PY2
result "status: every value main.qml stores is a declared property" $?

python3 - "${UI}/FullView.qml" <<'PY'
import sys
src = open(sys.argv[1], encoding="utf-8").read()
need = ['i18n("Kill switch")', 'i18n("Blocks the internet if the VPN drops")', 'i18n("Auto-connect on open Wi-Fi")',
        'i18n("Open NordVPN")', 'view.readiness === "Sign in needed"', 'i18n("Add Surfshark config…")',
        'view.readiness === "Add a config"', 'i18n("Open Surfshark app")', 'i18n("Fastest")',
        'i18n("Get a config from your Surfshark account → Manual setup → WireGuard")',
        'https://my.surfshark.com/vpn/manual-setup/main', 'Qt.openUrlExternally(link)',
        'nameFilters: [i18n("WireGuard configs (*.conf)")]', 'i18n("Search countries")',
        'i18n("Disconnect")', 'i18n("Connect")', 'i18np("Connected for %1 min"', 'text: "NordVPN"', 'text: "Surfshark"']
missing = [n for n in need if n not in src]
for m in missing: print("    missing", m)
sys.exit(0 if not missing else 1)
PY
result "wording and controls: kill switch, auto-connect, provider actions, Surfshark how-to, *.conf, Fastest" $?
! grep -nE '#[0-9a-fA-F]{3,8}\b|Qt\.(rgba?|hsla?|hsva?)\(|color:\s*"' "${UI}"/*.qml "${UI}"/kit/*.qml
result "colours: no hard-coded colour literals (the view and its kit)" $?

# The app kit (a copy of Shield's, compared with it in the OS repository) is imported by FullView.
grep -qx 'import "kit" as Kit' "${UI}/FullView.qml"
result "kit: FullView imports it" $?
# The window is an app, the tray popup compact; Open Novrin VPN in the compact view.
grep -q 'readonly property bool appMode: store.windowed && width >= 720' "${UI}/FullView.qml" \
    && grep -q 'onClicked: {$' "${UI}/FullView.qml" && grep -q 'view.store.openWindow();' "${UI}/FullView.qml" \
    && grep -q 'text: i18n("Open Novrin VPN")' "${UI}/FullView.qml" \
    && grep -q 'Layout.minimumWidth: root.windowed ? Kirigami.Units.gridUnit \* 52' "${UI}/main.qml" \
    && grep -q 'Layout.minimumHeight: root.windowed ? Kirigami.Units.gridUnit \* 34' "${UI}/main.qml"
result "window: an app at 52x34 gridUnit at least; the popup opens it with Open Novrin VPN" $?
# Remove applies only to profiles added by hand; list locations are "Country – City".
grep -q 'visible: view.chosen === "surfshark" && !view.isListLocation(row.modelData)' "${UI}/FullView.qml" \
    && grep -q 'function isListLocation(name) { return name.indexOf(" – ") >= 0; }' "${UI}/FullView.qml"
result "locations: Remove only for Surfshark profiles added by hand" $?

# R22: the tray icon is the theme's network-vpn glyph, the disconnected variant when off.
grep -q 'Plasmoid.icon: vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"' "${UI}/main.qml"
result "R22: the tray icon is the theme's network-vpn glyph, the disconnected variant when off" $?

# The Start entry and the dock use the app's own icon, shipped in hicolor (scalable and 256 px).
ok=0
grep -qx 'Icon=org.novrin.vpn' "${DESKTOP}" || ok=1
python3 - "${RUNTIME}/icons/hicolor/scalable/apps/org.novrin.vpn.svg" <<'PY' || ok=1
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
sys.exit(0 if root.tag.endswith("svg") and root.get("viewBox") == "0 0 512 512" else 1)
PY
head -c 8 "${RUNTIME}/icons/hicolor/256x256/apps/org.novrin.vpn.png" | od -An -tx1 | grep -q '89 50 4e 47 0d 0a 1a 0a' || ok=1
python3 -c 'import struct,sys; d=open(sys.argv[1],"rb").read(24); sys.exit(0 if struct.unpack(">II", d[16:24]) == (256, 256) else 1)' \
    "${RUNTIME}/icons/hicolor/256x256/apps/org.novrin.vpn.png" || ok=1
result "app icon: the desktop entry uses org.novrin.vpn, shipped as a valid SVG and a 256x256 PNG" "${ok}"

grep -qx 'Exec=plasmawindowed org.novrin.vpn' "${DESKTOP}" && grep -qx 'Name=Novrin VPN' "${DESKTOP}" \
    && grep -qx 'Categories=System;' "${DESKTOP}"
result "desktop entry: Novrin VPN opens plasmawindowed org.novrin.vpn" $?

if command -v qmllint >/dev/null 2>&1; then
    qmllint "${UI}"/*.qml "${UI}"/kit/*.qml >/dev/null 2>&1
    result "qmllint" $?
else
    echo "skip qmllint (not installed)"
fi

# R16-1: plasmawindowed puts the applet in an Application-form-factor containment (formfactor=4 in
# ~/.config/plasmawindowed-appletsrc), so a window must count as windowed there, not only on Planar.
grep -qF 'readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application' \
    "${UI}/main.qml"
result "a plasmawindowed window (Application form factor) opens the full app, not the popup (R16-1)" $?

# R19: the tray icon's right-click menu (Plasmoid.contextualActions, which the tray's menu lists)
# and a double click on the tray icon opening the app window (the first click's popup closed again).
# The actions run commands only through main.qml's functions, which the commands check above holds.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
src = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
WANT = [(("Open Novrin VPN",), "root.openWindow()"),
        (("Connect", "Disconnect"), 'root.vpnState === "disconnected" ? root.connect() : root.disconnect()'),
        (("Kill switch: On", "Kill switch: Off"), 'root.setKillswitch(root.vpnStatus.killswitch !== "on")')]
bad = []
m = re.search(r"\n    Plasmoid\.contextualActions: \[\n(.*?)\n    \]\n", src, re.S)
actions = re.findall(r"PlasmaCore\.Action \{(.*?)\n        \}", m.group(1), re.S) if m else []
if len(actions) != len(WANT): bad.append(f"{len(actions)} actions, want {len(WANT)}")
for body, (texts, trigger) in zip(actions, WANT):
    for t in texts:
        if f'i18n("{t}")' not in body: bad.append(f"no text {t!r}")
    got = re.search(r"onTriggered: (.*)", body)
    if (got.group(1).strip() if got else None) != trigger: bad.append(f"{texts[0]}: onTriggered {got and got.group(1)!r}, want {trigger!r}")
    if re.search(r"(?<![\w.-])(run|vpn)\(", body): bad.append(f"{texts[0]}: runs a command itself")
# Connect goes only when the view's Connect could (one canConnect for both), after reading what
# the popup reads when it opens (providers and places).
if len(actions) == 3 and "root.canConnect" not in actions[1]: bad.append("Connect does not wait for canConnect")
if "readonly property bool canConnect: store.canConnect" not in full: bad.append("the view and the menu do not share canConnect")
if not re.search(r"function onContextualActionsAboutToShow\(\) \{ root\.refreshAll\(\); \}", src):
    bad.append("nothing is read as the menu opens")
c = re.search(r"compactRepresentation: MouseArea \{(.*?)\n    \}\n", src, re.S)
c = c.group(1) if c else ""
if "onClicked: root.expanded = !root.expanded" not in c: bad.append("a single click no longer toggles the popup")
if not re.search(r"onDoubleClicked: \{\s*root\.expanded = false;\s*root\.openWindow\(\);\s*\}", c):
    bad.append("onDoubleClicked does not close the popup and call openWindow()")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "tray menu: Open Novrin VPN, Connect/Disconnect, Kill switch: On/Off; a double click opens the window (R19)" $?

# R21: plasmawindowed sets the window title to the plasmoid's name, which the OS's KWin rule
# (/etc/xdg/kwinrulesrc) matches to give the window this app's dock icon and name.
! grep -qE 'Plasmoid\.title|^\s*title:' "${UI}/main.qml"
result "R21: main.qml leaves the window title at the plasmoid's name, which the KWin rule matches" $?

# R22: an injected-parameter-style bare `expanded` in a handler logs "Parameter "expanded" is not declared".
! grep -qE 'on[A-Za-z]+Changed: *(\{ *)?if \(expanded\)' "${PLASMOID}/contents/ui/main.qml"
result "R22: onExpandedChanged reads root.expanded, not a bare expanded" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
