#!/usr/bin/env bash
# Static checks for the Novrin VPN tray plasmoid (org.novrin.vpn): its metadata, the only commands
# it runs (the novrin-vpn contract), the tray icon's state colours, the private-key, remove and
# add-device confirmations, polling only while open, the wording, theme colours and its desktop entry.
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
# is a command line of the novrin-vpn 2.0 contract (NAME, FILE: the values chosen), and
# every command of the contract the view needs is used.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
CONTRACT = {
    ("status",), ("profiles",), ("server", "status"),
    ("connect",), ("connect", "NAME"), ("disconnect",),
    ("import", "FILE"), ("forget-file", "FILE"), ("remove", "NAME"),
    ("killswitch", "on"), ("killswitch", "off"), ("autoconnect-untrusted", "on"), ("autoconnect-untrusted", "off"),
    ("reconnect-last", "on"), ("reconnect-last", "off"),
    ("server", "add-device", "NAME"), ("server", "forget-qr"),
}
VARS = {"name": "NAME", "file": "FILE"}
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
# The client commands are the CLI's: its usage lists import, forget-file, remove, connect [NAME] and
# reconnect-last on|off. (The server subcommands come with the CLI's server work.)
grep -q 'novrin-vpn import FILE.conf \[NAME\] | forget-file FILE.conf | remove NAME | connect \[NAME\]" >&2' "${RUNTIME}/bin/novrin-vpn" \
    && grep -q 'reconnect-last on|off" >&2' "${RUNTIME}/bin/novrin-vpn"
result "contract: the CLI's usage has import, forget-file, remove, connect [NAME] and reconnect-last" $?

# Status: keyValues keeps server_mode and last_profile (with spaces, or empty); profiles are the
# CLI's tab lines NAME, host:port, active|inactive.
node - "${UI}/main.qml" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const fn = name => src.match(new RegExp("function " + name + "\\(text\\) \\{[\\s\\S]*?\\n    \\}"))[0];
const keyValues = new Function(fn("keyValues") + "; return keyValues;")();
const lines = new Function(fn("lines") + "; return lines;")();
const profileList = new Function("lines", fn("profileList") + "; return profileList;")(lines);
const bad = [];
let kv = keyValues("state=disconnected\nserver_mode=yes\nlast_profile=Mum's house\nendpoint=\n");
if (kv.server_mode !== "yes" || kv.last_profile !== "Mum's house" || kv.endpoint !== "") bad.push("server_mode / last_profile / empty endpoint not kept");
const p = profileList("Home\thome.example.net:51820\tactive\nMum's house\t203.0.113.24:51820\tinactive\n\n");
if (JSON.stringify(p) !== JSON.stringify([{ name: "Home", endpoint: "home.example.net:51820", active: true },
                                          { name: "Mum's house", endpoint: "203.0.113.24:51820", active: false }])) bad.push("profiles: " + JSON.stringify(p));
if (profileList("").length !== 0) bad.push("no profiles is not an empty list");
if (!/readonly property bool serverMode: vpnStatus\.server_mode === "yes"/.test(src)) bad.push("serverMode does not read server_mode");
if (!/if \(root\.serverMode\) root\.refreshServer\(\);/.test(src)) bad.push("server status is not read on the server PC");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "status: server_mode and last_profile parsed; profiles from the tab lines; server status only on the server PC" $?

# Connect: possible with a profile and not on the server PC; connect("") lets the CLI pick, a profile
# row connects that profile; on the server PC there is no Connect (round button, popup, tray menu).
node - "${UI}" <<'JS'
const fs = require("fs");
const main = fs.readFileSync(process.argv[2] + "/main.qml", "utf8");
const full = fs.readFileSync(process.argv[2] + "/FullView.qml", "utf8");
const bad = [];
const m = main.match(/readonly property bool canConnect: (.*)/);
if (!m) bad.push("no canConnect");
else {
    const f = new Function("serverMode", "profiles", "return " + m[1]);
    [[false, [], false], [false, [{ name: "Home" }], true], [true, [{ name: "Home" }], false]]
        .forEach(([s, p, want]) => { if (f(s, p) !== want) bad.push(`canConnect(server ${s}, ${p.length} profiles) is not ${want}`); });
}
if (!/function connect\(name\) \{\s*if \(serverMode \|\| !act\("connect"\)\) return;/.test(main)) bad.push("connect() runs on the server PC");
if (!main.includes('if (name) vpn(["connect", name], done);') || !main.includes('else vpn(["connect"], done);')) bad.push("connect(name) / connect() lines");
if (!full.includes("onClicked: view.serverMode ? view.askDeviceName() : view.toggleConnection()")) bad.push("the round button is not Add a device on the server PC");
if (!/PillButton \{\s*visible: !view\.serverMode\s*primary: view\.store\.vpnState === "disconnected"/.test(full)) bad.push("the popup's Connect shows on the server PC");
if (!full.includes("function pick() { if (row.canPick) view.store.connect(row.modelData.name); }")) bad.push("a profile row does not connect that profile");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "connect: needs a profile, never on the server PC; the CLI picks, or the profile row's own" $?

# Add a device (server PC): add-device's one stderr line becomes plain words; the QR sheet opens on
# its qr= path and Done (or Escape, or its close cross) runs forget-qr, which deletes the QR files.
node - "${UI}" <<'JS'
const fs = require("fs");
const main = fs.readFileSync(process.argv[2] + "/main.qml", "utf8");
const full = fs.readFileSync(process.argv[2] + "/FullView.qml", "utf8");
const bad = [];
const body = main.match(/function deviceError\(err, name\) \{[\s\S]*?\n    \}/);
if (!body) bad.push("no deviceError");
else {
    const i18n = (s, ...a) => a.reduce((t, v, i) => t.replace("%" + (i + 1), v), s);
    const f = new Function("i18n", body[0] + "; return deviceError;")(i18n);
    const want = [["vpn is not enabled", "turned off"], ["device Phone exists", "A device called Phone already exists"],
                  ["invalid name", "That name cannot be used"], ["could not write the device file", "your home folder"], ["novrin-vpn: disk full", "disk full"], ["", "could not be added"]];
    want.forEach(([e, w]) => { const got = f(e, "Phone"); if (!got.includes(w) || got.includes("novrin-vpn:")) bad.push(`deviceError(${JSON.stringify(e)}) = ${got}`); });
}
if (!/root\.deviceQr = root\.messageOk \? out\.qr : "";/.test(main)) bad.push("the QR path is not kept from qr=");
if (!/open: view\.store\.deviceQr !== ""/.test(full)) bad.push("the QR sheet does not open on deviceQr");
if (!/onCloseRequested: view\.store\.forgetQr\(\)/.test(full)) bad.push("closing the QR sheet does not forget the QR");
if (!/text: i18n\("Done"\)\s*onClicked: view\.store\.forgetQr\(\)/.test(full)) bad.push("Done does not forget the QR");
if (!/Shortcut \{\s*sequence: "Escape"\s*enabled: view\.appMode && view\.store\.deviceQr !== ""\s*onActivated: view\.store\.forgetQr\(\)/.test(full)) bad.push("Escape does not forget the QR");
if (!full.includes('i18n("Scan this with Novrin VPN on your phone")')) bad.push("no scan line");
if (!full.includes('"file://" + encodeURI(view.store.deviceQr)')) bad.push("the QR is not shown from its file");
if (!full.includes('i18n("No public name set — devices can only connect at home")')) bad.push("no home-only line for an empty endpoint");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "add a device: plain-word errors; the QR sheet shows qr=, and Done, Escape or close run forget-qr" $?
grep -qF 'i18n("The device'"'"'s setup file stays in ~/.local/share/novrin-server/wireguard/%1.conf. Delete it once the phone has it.", view.store.deviceName)' "${UI}/FullView.qml"
result "the QR sheet says where the device's setup file stays, to delete once the phone has it" $?

# The Reconnect tile's switch "Reconnect to my last profile" runs novrin-vpn reconnect-last on|off;
# Auto-connect on open Wi-Fi is a switch on its own tile.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
main = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
bad = []
tile = full.find('title: i18n("Reconnect to my last profile")')
if tile < 0: bad.append("no tile titled Reconnect to my last profile")
sw = re.search(r'Kit\.NovrinSwitch \{(?:(?!Kit\.NovrinSwitch).)*?Accessible\.name: i18n\("Reconnect to my last profile"\)(.*?)\n                    \}', full, re.S)
if not sw: bad.append("no switch named Reconnect to my last profile")
else:
    if not (0 <= tile < sw.start() and full.find("Kit.GlassTile {", tile, sw.start()) < 0): bad.append("the switch is not on the Reconnect tile")
    for want in ('checked: view.st.reconnect_last === "on"', "enabled: !view.busy", "const want = checked;",
                 'checked = Qt.binding(() => view.st.reconnect_last === "on");', "view.store.setReconnectLast(want);"):
        if want not in sw.group(1): bad.append("switch: missing " + want)
f = re.search(r"function setReconnectLast\(on\) \{(.*?)\n    \}", main, re.S)
if not f: bad.append("no setReconnectLast")
else:
    for want in ('if (!act("reconnect-last")) return;', "finished(", 'if (on) vpn(["reconnect-last", "on"], done);',
                 'else vpn(["reconnect-last", "off"], done);'):
        if want not in f.group(1): bad.append("setReconnectLast: missing " + want)
j = full.find('title: i18n("Auto-connect on open Wi-Fi")')
if j < 0 or full.find("Kit.GlassTile {", j) < full.find('Accessible.name: i18n("Auto-connect on open Wi-Fi")', j) or "view.store.setAutoconnect(want);" not in full[j:]:
    bad.append("Auto-connect on open Wi-Fi is not a switch on its tile")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "settings: the Reconnect tile's switch runs reconnect-last on|off; Auto-connect on its tile" $?

# Adding a device starts only from the name prompt (its name checked as the CLI checks it).
python3 - "${UI}" <<'PY'
import pathlib, re, sys
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
main = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
ok = full.count("addDevice(") == 1 and "onAccepted: if (deviceField.acceptableInput) view.store.addDevice(deviceField.text)" in full
ok &= "regularExpression: /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,31}$/" in full
ok &= "addDevice(" not in main.replace("function addDevice(", "")
ok &= main.count('"server", "add-device"') == 1 and main.count('"server", "forget-qr"') == 1
sys.exit(0 if ok else 1)
PY
result "add a device: only from the name prompt, whose name rule is the CLI's" $?

# Tray icon colours, evaluated: positive connected, neutral connecting and when the kill switch is
# on and the VPN down (amber, as the view's attention state), the plain text colour when simply disconnected.
node - "${UI}/main.qml" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const body = src.match(/function iconColor\(state, killswitch\) \{[\s\S]*?\n    \}/)[0];
const Kirigami = { Theme: { textColor: "text", positiveTextColor: "positive", neutralTextColor: "neutral", negativeTextColor: "negative" } };
const iconColor = new Function("Kirigami", body + "; return iconColor;")(Kirigami);
const want = [["connected", "off", "positive"], ["connected", "on", "positive"], ["connecting", "off", "neutral"],
              ["connecting", "on", "neutral"], ["disconnected", "off", "text"], ["disconnected", "on", "neutral"],
              ["disconnected", undefined, "text"]];
const bad = want.filter(([s, k, c]) => iconColor(s, k) !== c);
bad.forEach(([s, k, c]) => console.log(`    ${s}/${k}: ${iconColor(s, k)}, want ${c}`));
process.exit(bad.length ? 1 : 0);
JS
result "icon tint: positive connected, neutral connecting and blocked by the kill switch, plain off" $?
grep -q 'isMask: true' "${UI}/main.qml" && grep -q 'color: root.iconColor(root.vpnState, root.vpnStatus.killswitch)' "${UI}/main.qml" \
    && grep -q 'source: root.vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"' "${UI}/main.qml" \
    && grep -q 'readonly property bool blocked: vpnState === "disconnected" && vpnStatus.killswitch === "on"' "${UI}/main.qml"
result "the tray icon is a mask tinted by the connection state and the kill switch" $?

# Deleting an imported file's original and removing a profile start only from their dialogs.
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
ok &= 'title: i18n("Delete the original file?")' in forget and 'subtitle: i18n("It contains your private key.")' in forget
ok &= 'text: i18n("Delete")' in forget
ok &= "forgetFile(" not in main.replace("function forgetFile(", "")
ok &= re.search(r'function forgetFile\(file\) \{[^}]*\["forget-file", file\]', main) is not None
ok &= main.count('["forget-file"') == 1
# The question is asked after a successful import only.
ok &= "if (answer.code === 0) root.imported(file);" in main and "confirmForget.open();" in full
ok &= bool(remove) and "view.store.removeProfile(confirmRemove.profile)" in remove and full.count("removeProfile(") == 1
ok &= 'title: i18n("Remove %1?", confirmRemove.profile)' in remove and 'text: i18n("Remove")' in remove
ok &= "removeProfile(" not in main.replace("function removeProfile(", "")
ok &= re.search(r'function removeProfile\(name\) \{[^}]*\["remove", name\]', main) is not None
ok &= main.count('["remove"') == 1
sys.exit(0 if ok else 1)
PY
result "confirmations: private-key delete prompt after import, and remove, run only from their dialogs" $?

# Polling: status every 5 s while open and connecting, otherwise every 30 s while open; a full
# read when it opens; one status read at load; no other timer (the counter's clock is FullView's).
python3 - "${UI}/main.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
timers = re.findall(r"Timer \{(.*?)\n    \}", src, re.S)
poll = [t for t in timers if "refresh" in t]
ok = (len(timers) == 1 and len(poll) == 1
      and 'interval: root.vpnState === "connecting" ? 5 * 1000 : 30 * 1000' in poll[0]
      and "running: root.viewOpen" in poll[0]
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
need = ['i18n("Kill switch")', 'i18n("Blocks the internet if the tunnel drops")', 'i18n("Auto-connect on open Wi-Fi")',
        'i18n("Reconnect to my last profile")', 'i18n("Profiles")', 'i18n("Import…")', 'i18n("Remove…")',
        'nameFilters: [i18n("WireGuard configs (*.conf)")]', 'i18n("This PC is your VPN server")', 'i18n("Add a device")',
        'i18n("Disconnect")', 'i18n("Connect")', 'i18n("WireGuard · connected for %1"', 'i18n("Exit: %1"',
        'i18n("Add your home server: on your Novrin Server PC open Novrin VPN → Add a device, or import the .conf file it made.")']
missing = [n for n in need if n not in src]
for m in missing: print("    missing", m)
sys.exit(0 if not missing else 1)
PY
result "wording and controls: tiles, profiles, import *.conf, server PC, the empty state" $?
# The Novrin look's fixed palette lives in one place, the kit's design tokens (kit/Tokens.qml).
palette_free=("${UI}"/*.qml)
for f in "${UI}"/kit/*.qml; do [[ "${f}" == */Tokens.qml ]] || palette_free+=("${f}"); done
! grep -nE '#[0-9a-fA-F]{3,8}\b|Qt\.(rgba?|hsla?|hsva?)\(|color:\s*"' "${palette_free[@]}"
result "colours: no hard-coded colour literals (the view and its kit) outside the kit's Tokens.qml" $?

# Colour styles (design-tokens.md §10): Novrin, Violet, Emerald and Ember each define every token,
# as colours (#rrggbb or #aarrggbb), with the right number of stops; Novrin is the default.
python3 - "${UI}/kit/Tokens.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
block = re.search(r"readonly property var styles: \(\{(.*?)\n    \}\)", src, re.S)
SHAPE = {"backdrop": 3, "glowTopLeft": 1, "glowBottomRight": 1, "accent": 3, "glow": 1, "selectedFill": 1,
         "emblem": 3, "heroOff": 2, "heroOffGlow": 1, "heroConnecting": 2, "heroConnectingGlow": 1}
bad = [] if block else ["no styles block"]
styles = re.findall(r"\n        (\w+): \{(.*?)\n        \}", block.group(1), re.S) if block else []
if [n for n, _ in styles] != ["novrin", "violet", "emerald", "ember"]: bad.append(f"styles {[n for n, _ in styles]}")
for name, body in styles:
    found = {k: re.findall(r'"([^"]*)"', v) for k, v in re.findall(r"(\w+): (\[[^\]]*\]|\"[^\"]*\")", body)}
    if set(found) != set(SHAPE): bad.append(f"{name}: tokens {sorted(set(found) ^ set(SHAPE))}")
    for k, n in SHAPE.items():
        vals = found.get(k, [])
        if len(vals) != n or not all(re.fullmatch(r"#([0-9a-f]{6}|[0-9a-f]{8})", v) for v in vals): bad.append(f"{name}.{k}: {vals}")
if 'property string style: "novrin"' not in src or 'styleNames: ["novrin", "violet", "emerald", "ember"]' not in src: bad.append("default")
if "styles[style] !== undefined ? styles[style] : styles.novrin" not in src: bad.append("fallback")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "colour styles: novrin (default), violet, emerald and ember each define every §10 token" $?

# Status colours are the same in every style and none is red (attention is amber): every status
# token is a fixed literal, never the style's, and its hue is outside red (330°–20°).
python3 - "${UI}/kit/Tokens.qml" <<'PY'
import colorsys, re, sys
src = open(sys.argv[1], encoding="utf-8").read()
bad, seen = [], 0
for name, value in re.findall(r"readonly property color (status\w*): (.*)", src):
    seen += 1
    hexm = re.fullmatch(r'"#([0-9a-f]{6})"', value.strip())
    rgbm = re.fullmatch(r"rgba\((\d+), (\d+), (\d+), [\d.]+\)", value.strip())
    if not (hexm or rgbm): bad.append(f"{name}: not a fixed colour: {value}"); continue
    r, g, b = (int(hexm.group(1)[i:i + 2], 16) for i in (0, 2, 4)) if hexm else map(int, rgbm.groups())
    h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
    if s > 0.15 and (h * 360 >= 330 or h * 360 <= 20): bad.append(f"{name}: red {value}")
if seen < 8 or not re.search(r'statusAttention: "#fbbf24"', src): bad.append(f"status tokens: {seen}")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "colour styles: the status colours are fixed (the same in every style) and none is red" $?

# The style persists as the plasmoid's colourStyle entry (contents/config/main.xml, default novrin):
# main.qml reads and writes Plasmoid.configuration; the view's Tokens takes it; no CLI command.
python3 - "${PLASMOID}/contents/config/main.xml" "${UI}/main.qml" "${UI}/FullView.qml" <<'PY'
import re, sys
import xml.etree.ElementTree as ET
kcfg, main, full = (open(f, encoding="utf-8").read() for f in sys.argv[1:4])
ns = {"k": "http://www.kde.org/standards/kcfg/1.0"}
entry = ET.fromstring(kcfg).find(".//k:entry[@name='colourStyle']", ns)
ok = entry is not None and entry.get("type") == "String" and entry.findtext("k:default", namespaces=ns) == "novrin"
ok &= 'readonly property string colourStyle: Plasmoid.configuration.colourStyle || "novrin"' in main
ok &= "function setColourStyle(name) { Plasmoid.configuration.colourStyle = name; }" in main
ok &= main.count("Plasmoid.configuration.colourStyle =") == 1
ok &= "Kit.Tokens { style: view.store.colourStyle }" in full
ok &= "view.store.setColourStyle(styleName)" in full and not re.search(r'vpn\(\[[^\]]*(colou?r|style)', main, re.I)
sys.exit(0 if ok else 1)
PY
result "colour styles: persisted as the plasmoid's colourStyle entry (main.xml), not through the CLI" $?

# Settings → Colour style: four swatches from the style list, each a radio button with its name,
# reachable by keyboard (Tab, Return/Enter, Space), showing which one is chosen.
python3 - "${UI}/FullView.qml" <<'PY'
import re, sys
full = open(sys.argv[1], encoding="utf-8").read()
sw = re.search(r"component Swatch: T\.AbstractButton \{(.*?)\n    \}\n", full, re.S)
body = sw.group(1) if sw else ""
ok = 'title: i18n("Colour style")' in full and "model: view.tokens.styleNames" in full
ok &= all(f'{k}: i18n("{v}")' in full for k, v in [("novrin", "Novrin"), ("violet", "Violet"), ("emerald", "Emerald"), ("ember", "Ember")])
ok &= all(x in body for x in ["focusPolicy: Qt.StrongFocus", "Accessible.role: Accessible.RadioButton", "Accessible.name: text",
                              "Accessible.checked: selected", "Keys.onReturnPressed", "swatch.visualFocus", "view.tokens.selectedFill"])
sys.exit(0 if ok else 1)
PY
result "settings: Colour style, four swatches with names, keyboard reach and the chosen one shown" $?

# Motion: every endless animation in the view and its kit runs only while live (shown) and not under
# reduced motion; the hero's and the round button's loops only while connecting; the backdrop's
# drift is never asked for. Layout moves (hero height, the tiles' gap) use the spring tokens.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
ui = pathlib.Path(sys.argv[1])
bad, loops = [], 0
for f in [ui / "FullView.qml", *sorted((ui / "kit").glob("*.qml"))]:
    lines = f.read_text(encoding="utf-8").splitlines()
    for n, line in enumerate(lines):
        if "loops: Animation.Infinite" not in line: continue
        loops += 1
        run = next((l for l in reversed(lines[max(0, n - 8):n]) if l.strip().startswith("running:")), "")
        if not (re.search(r"\b\w+\.live\b", run) and re.search(r"!\w+\.tokens\.reducedMotion\b", run)):
            bad.append(f"{f.name}:{n + 1}: {run.strip() or 'no running binding'}")
        if f.name in ("HeroCard.qml", "RoundAction.qml") and '.mode === "connecting"' not in run:
            bad.append(f"{f.name}:{n + 1}: loops while not connecting")
        if f.name == "NovrinBackdrop.qml" and "backdrop.moving" not in run: bad.append(f"{f.name}: drift without moving")
full = (ui / "FullView.qml").read_text(encoding="utf-8")
if "moving:" in full: bad.append("FullView asks the backdrop to drift")
hero = (ui / "kit" / "HeroCard.qml").read_text(encoding="utf-8")
if 'property: "phase"' not in hero: bad.append("no globe turn")
spring = "duration: view.tokens.durationLayout; easing.type: view.tokens.easeSpring; easing.overshoot: view.tokens.springOvershoot"
for prop in ("gap", "height"):
    if f"Behavior on {prop} {{ NumberAnimation {{ {spring} }} }}" not in full: bad.append(f"no spring on {prop}")
if "readonly property bool heroFocus: connected || connecting || page === 1" not in full: bad.append("heroFocus")
if loops < 7: bad.append(f"only {loops} loops seen")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "motion: loops only while live, connecting and not reduced; layout moves on the spring" $?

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
        (("Connect", "Disconnect"), 'root.vpnState === "disconnected" ? root.connect("") : root.disconnect()'),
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
# the popup reads when it opens (status and profiles); hidden on the server PC.
if len(actions) == 3 and "root.canConnect" not in actions[1]: bad.append("Connect does not wait for canConnect")
if len(actions) == 3 and "visible: !root.serverMode" not in actions[1]: bad.append("Connect shows on the server PC")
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

# Packaging: the spec's %files lists every file of the widget's tree (rpmbuild stops on an
# installed but unpackaged file, or on a listed one missing), each of its directories, and the
# same widget files as packaging/files-expected.txt.
python3 - "${PLASMOID}" "${HERE}/../packaging/novrin-vpn.spec" "${HERE}/../packaging/files-expected.txt" <<'PY'
import os, pathlib, subprocess, sys
root, spec, expected = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
PRE = "/usr/share/plasma/plasmoids/org.novrin.vpn"
lines = open(spec, encoding="utf-8").read().split("\n%files", 1)[1].split("\n%changelog", 1)[0].splitlines()
listed = {l.split("%{plasmoiddir}", 1)[1] for l in lines if l.startswith("%{plasmoiddir}")}
dirs = {l.split("%{plasmoiddir}", 1)[1] for l in lines if l.startswith("%dir %{plasmoiddir}")}
env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
tracked = subprocess.run(["git", "-C", str(root), "ls-files", "--", "."], capture_output=True, text=True, env=env).stdout.split()
tree = {"/" + f for f in tracked}
want_dirs = {""}
for f in tree:
    for p in pathlib.PurePosixPath(f).parents:
        if str(p) != "/": want_dirs.add(str(p))
exp = {l.split()[1][len(PRE):] for l in open(expected, encoding="utf-8") if l.split()[1].startswith(PRE + "/")}
bad = [f"not in %files: {f}" for f in sorted(tree - listed)] + [f"in %files, not in the tree: {f}" for f in sorted(listed - tree)]
bad += [f"no %dir for {d or '/'}" for d in sorted(want_dirs - dirs)] + [f"%dir not in the tree: {d}" for d in sorted(dirs - want_dirs)]
bad += [f"files-expected.txt and %files differ: {f}" for f in sorted(exp ^ listed)]
if not tree: bad.append("no tracked files found")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "packaging: the spec's %files matches the widget's tree and files-expected.txt (files and directories)" $?

# Keyboard: every control the pointer can use in the window is reachable by Tab (a focusable control,
# or activeFocusOnTab), works with Enter and Space, gives assistive technology a name and a role and
# draws the focus ring; the switch draws it too; Escape closes an open sheet.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
ui = pathlib.Path(sys.argv[1])
full = (ui / "FullView.qml").read_text(encoding="utf-8")
tile = (ui / "kit" / "GlassTile.qml").read_text(encoding="utf-8")
switch = (ui / "kit" / "NovrinSwitch.qml").read_text(encoding="utf-8")

def objects(src):  # (type, text) of every QML object block, outermost first
    out = []
    for m in re.finditer(r"((?:\w+\.)?[A-Z]\w*)\s*\{", src):
        depth = 0
        for k in range(m.end() - 1, len(src)):
            if src[k] == "{": depth += 1
            elif src[k] == "}":
                depth -= 1
                if depth == 0: out.append((m.group(1), src[m.start():k + 1])); break
    return out
def resolve(src, kind, text):  # a use of an inline component, with the component's own definition
    comp = re.search(r"component " + re.escape(kind) + r":\s*", src)
    if not comp: return kind, text
    base, body = next(o for o in objects(src[comp.end():]))
    return base, body + "\n" + text
def smallest(src, needle, within=None):
    scope = within if within is not None else src
    hits = [o for o in objects(scope) if needle in o[1]]
    return resolve(src, *min(hits, key=lambda o: len(o[1]))) if hits else ("", "")
def delegate(src, owner_needle):
    owner = smallest(src, owner_needle)[1]
    m = re.search(r"delegate:\s*", owner)
    if not m: return "", ""
    return resolve(src, *objects(owner[m.end():])[0])
def component(src, name):
    m = re.search(r"component " + name + r":\s*", src)
    return objects(src[m.end():])[0][1] if m else ""

CONTROLS = ("T.AbstractButton", "T.ItemDelegate", "T.Button", "T.Switch")
def check(label, kind, text):
    bad = []
    control = kind in CONTROLS
    if not text: return [f"{label}: not found"]
    if not control and not re.search(r"\bactiveFocusOnTab:\s*(true|\w+\.interactive)\b", text): bad.append(f"{label}: not reachable by Tab")
    if "Accessible.name:" not in text or "Accessible.role:" not in text: bad.append(f"{label}: no Accessible.name and role")
    if not re.search(r"Key_Return|onReturnPressed", text) or not re.search(r"Key_Enter|onEnterPressed", text): bad.append(f"{label}: Enter does not activate it")
    if not control and "Key_Space" not in text: bad.append(f"{label}: Space does not activate it")
    if "focusRing" not in text or not re.search(r"\b(visualFocus|activeFocus)\b", text): bad.append(f"{label}: no focus ring")
    return bad

bad = []
bad += check("rail items", *delegate(full, 'i18n("Home")'))
bad += check("rail Refresh", *smallest(full, 'i18n("Refresh")'))
bad += check("interactive tiles", "Item", tile)
bad += check("profile rows", *delegate(full, "model: view.store.profiles"))
bad += check("sheet close", *smallest(full, 'i18n("Close")', component(full, "Sheet")))
bad += check("message close", *smallest(full, 'i18n("Close")', component(full, "Message")))
if "focusRing" not in switch or not re.search(r"\b(visualFocus|activeFocus)\b", switch): bad.append("switch: no focus ring")
if not re.search(r'Shortcut \{[^}]*sequences?: [^\n]*(Escape|StandardKey\.Cancel)[^}]*onActivated: view\.page = 0', full, re.S):
    bad.append("Escape does not close an open sheet")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "keyboard: rail, Refresh, tiles, profile rows and both close buttons take Tab, Enter and Space, are named, show the ring; Escape closes a sheet" $?

# Refresh: a rail button reads everything again (a profile imported elsewhere shows up); so does
# the window each time it is shown again.
python3 - "${UI}/FullView.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
ok = (re.search(r'RailButton \{[^}]*text: i18n\("Refresh"\)[^}]*icon\.name: "view-refresh"[^}]*onClicked: view\.store\.refreshAll\(\)', src, re.S) is not None
      and re.search(r"onLiveChanged: if \(view\.live && view\.store\.windowed\) view\.store\.refreshAll\(\)", src) is not None)
sys.exit(0 if ok else 1)
PY
result "refresh: a Refresh rail button (view-refresh) calls refreshAll(); the window reads again when shown" $?

# Idle: every endless animation of the kit and the view's 1 s clock run only while the window is
# shown (live: visible, not minimised); the view passes live to each kit piece that animates.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
ui = pathlib.Path(sys.argv[1])
full = (ui / "FullView.qml").read_text(encoding="utf-8")
bad = []
for f in sorted((ui / "kit").glob("*.qml")):
    src = f.read_text(encoding="utf-8")
    for m in re.finditer(r"running: ([^\n]*)\n\s*loops: Animation\.Infinite", src):
        if not re.search(r"\b\w+\.live &&", m.group(1)): bad.append(f"{f.name}: runs while not live: {m.group(1)}")
    if "Animation.Infinite" in src and "property bool live: true" not in src: bad.append(f"{f.name}: no live property")
if not re.search(r"readonly property bool live: view\.visible && [^\n]*Window\.window[^\n]*Window\.Minimized", full): bad.append("FullView: no live")
if not re.search(r"Timer \{[^}]*running: view\.live && view\.connected", full, re.S): bad.append("FullView: the clock runs while not live")
for kind in ("NovrinBackdrop", "HeroCard", "RoundAction"):
    for m in re.finditer(r"Kit\." + kind + r" \{", full):
        if "live: view.live" not in full[m.end():m.end() + 400].split("\n        }")[0] and "live: view.live" not in full[m.start():m.start() + 200]:
            bad.append(f"FullView: a {kind} without live")
for m in re.finditer(r"Kit\.StatusDot \{([^}]*)\}", full):
    if "pulse:" in m.group(1) and "live: view.live" not in m.group(1): bad.append("FullView: a pulsing StatusDot without live")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "idle: endless animations and the clock run only while the window is shown" $?

# Wording: no promise the app cannot keep, anywhere in its QML (comments included): whole words,
# any case.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
BANNED = re.compile(r"(?<![\w-])(protected|protection|secure|safe|anonymous|untraceable|military-grade|not\s+private)(?![\w-])", re.I)
bad = []
for f in sorted(pathlib.Path(sys.argv[1]).rglob("*.qml")):
    for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
        for m in BANNED.finditer(line): bad.append(f"{f.name}:{n}: {m.group(0)}")
GONE = re.compile(r"nord|surfshark", re.I)  # 2.0: the user's own server only
for f in sorted(pathlib.Path(sys.argv[1]).rglob("*.qml")):
    for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
        for m in GONE.finditer(line): bad.append(f"{f.name}:{n}: {m.group(0)}")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "wording: no protected, protection, secure, safe, anonymous, untraceable, military-grade, \"not private\", NordVPN or Surfshark in the QML" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
