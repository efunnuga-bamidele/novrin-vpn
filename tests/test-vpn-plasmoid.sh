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
    ("connect", "last"), ("reconnect-last", "on"), ("reconnect-last", "off"),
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
# The contract's newer lines are the CLI's: its usage lists connect last and reconnect-last on|off.
grep -q 'connect surfshark LOCATION|PROFILE | connect last" >&2' "${RUNTIME}/bin/novrin-vpn" \
    && grep -q 'novrin-vpn reconnect-last on|off" >&2' "${RUNTIME}/bin/novrin-vpn"
result "contract: the CLI's usage has connect last and reconnect-last on|off" $?

# Status: keyValues keeps reconnect_last and last_label (with spaces, or empty when nothing is
# recorded), and the plasmoid reads both.
node - "${UI}/main.qml" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const body = src.match(/function keyValues\(text\) \{[\s\S]*?\n    \}/)[0];
const keyValues = new Function(body + "; return keyValues;")();
const bad = [];
let kv = keyValues("state=disconnected\nreconnect_last=on\nnordvpn=ok\nlast_label=United Kingdom\n");
if (kv.reconnect_last !== "on" || kv.last_label !== "United Kingdom") bad.push("on / United Kingdom not kept");
kv = keyValues("reconnect_last=off\nlast_label=\n");
if (kv.reconnect_last !== "off" || kv.last_label !== "") bad.push("off / empty label not kept");
if (!src.includes("vpnStatus.reconnect_last") || !src.includes("vpnStatus.last_label")) bad.push("main.qml does not read reconnect_last and last_label");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "status: reconnect_last and last_label are parsed and read" $?

# Quick Connect (the main Connect button, the popup's switch, the tray menu's Connect): with
# nothing chosen here and a last choice to go back to (reconnect_last on, a label), it runs
# novrin-vpn connect last and says "Connect to <label>"; otherwise connect(), as before.
node - "${UI}" <<'JS'
const fs = require("fs");
const main = fs.readFileSync(process.argv[2] + "/main.qml", "utf8");
const full = fs.readFileSync(process.argv[2] + "/FullView.qml", "utf8");
const bad = [];
const expr = name => { const m = main.match(new RegExp("readonly property \\w+ " + name + ": (.*)")); return m ? m[1] : null; };
const ll = expr("lastLabel"), ql = expr("quickLast");
if (!ll || !ql) bad.push("lastLabel or quickLast missing");
else {
    const lastLabel = new Function("vpnStatus", "return " + ll);
    [[{ reconnect_last: "on", last_label: "United Kingdom" }, "United Kingdom"],
     [{ reconnect_last: "off", last_label: "United Kingdom" }, ""],
     [{ reconnect_last: "on", last_label: "" }, ""], [{}, ""]]
        .forEach(([st, want]) => { if (lastLabel(st) !== want) bad.push(`lastLabel(${JSON.stringify(st)}) is ${JSON.stringify(lastLabel(st))}, want ${JSON.stringify(want)}`); });
    const quickLast = new Function("provider", "location", "lastLabel", "return " + ql);
    [["", "", "France", true], ["", "", "", false], ["nordvpn", "", "France", false], ["", "Germany", "France", false]]
        .forEach(([p, l, lab, want]) => { if (quickLast(p, l, lab) !== want) bad.push(`quickLast("${p}", "${l}", "${lab}") is not ${want}`); });
}
const qc = main.match(/function quickConnect\(\) \{[\s\S]*?\n    \}/);
if (!qc) bad.push("no quickConnect()");
else {
    if (!qc[0].includes("if (!quickLast) { connect(); return; }")) bad.push("quickConnect does not fall back to connect()");
    if (!qc[0].includes('vpn(["connect", "last"], connectDone)')) bad.push("quickConnect does not run connect last");
}
if ((main.match(/"connect", "last"/g) || []).length !== 1) bad.push("connect last is run outside quickConnect");
if (!/function toggleConnection\(\) \{\s*if \(store\.vpnState === "disconnected"\) store\.quickConnect\(\);/.test(full)) bad.push("toggleConnection does not quick-connect");
const text = 'view.store.quickLast ? i18n("Connect to %1", view.store.lastLabel) : i18n("Connect")';
if (!full.includes("readonly property string connectText: " + text)) bad.push("no connectText");
if (!full.includes('text: view.store.vpnState === "disconnected" ? view.heroConnectText : i18n("Disconnect")')) bad.push("the hero button does not say heroConnectText");
if (!full.includes('Accessible.name: view.connected ? i18n("Disconnect") : view.connectText')) bad.push("the popup switch does not say connectText");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "Quick Connect: connect last, labelled \"Connect to <last_label>\" only with reconnect_last on and nothing chosen" $?

# Quick Connect's enabled state follows the LAST provider (status last_provider), not the shown one;
# without Quick Connect it is the shown provider's, as before.
node - "${UI}" <<'JS'
const fs = require("fs");
const main = fs.readFileSync(process.argv[2] + "/main.qml", "utf8");
const bad = [];
const prop = name => { const m = main.match(new RegExp("readonly property \\w+ " + name + ":([^\\n]*(?:\\n(?!    (?:readonly|property|function|//|\\n)|\\s*\\n)[^\\n]*)*)")); return m ? m[1].trim() : null; };
const cp = prop("connectProvider"), cc = prop("canConnect");
if (!cp || !cc) bad.push("connectProvider or canConnect missing");
else {
    const f = new Function("quickLast", "vpnStatus", "shownProvider", "providers", "profiles",
        "const connectProvider = " + cp + "; return " + cc);
    const run = (q, last, shown, nord, profs) => f(q, { last_provider: last }, shown, { nordvpn: nord }, profs);
    [[true, "nordvpn", "surfshark", "Ready", [], true],        // last is NordVPN, ready; Surfshark shown with no profiles
     [true, "surfshark", "nordvpn", "Ready", [], false],       // last is Surfshark with no profiles; NordVPN shown ready
     [true, "surfshark", "nordvpn", "Sign in needed", ["uk-lon"], true],
     [false, "surfshark", "nordvpn", "Ready", [], true],       // not quick: the shown provider decides
     [false, "nordvpn", "surfshark", "Ready", [], false],
     [true, "", "nordvpn", "Ready", [], true]]                 // no last provider reported: the shown one
        .forEach(([q, last, shown, nord, profs, want]) => { if (run(q, last, shown, nord, profs) !== want) bad.push(`canConnect(quick ${q}, last "${last}", shown "${shown}", nord "${nord}", ${profs.length} profiles) is not ${want}`); });
}
if (!/enabled: root\.acting === "" && root\.statusError === "" && \(root\.vpnState !== "disconnected" \|\| root\.canConnect\)/.test(main)) bad.push("the tray Connect does not follow canConnect");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "Quick Connect: the button's enabled state follows the last provider's readiness, else the shown one's" $?

# The round button says "Connect to <place>" only when it fits its label (RoundAction's roundLabelWidth
# at typeRoundLabel, bold) in two lines
# (a hidden twin Label measures it: no character counts); else the plain "Connect".
node - "${UI}" <<'JS'
const fs = require("fs");
const full = fs.readFileSync(process.argv[2] + "/FullView.qml", "utf8");
const bad = [];
const probe = full.match(/Text \{\s*id: fitProbe([\s\S]*?)\n\s*\}/);
if (!probe) bad.push("no fitProbe label");
else {
    if (!/visible: false/.test(probe[1])) bad.push("fitProbe is visible");
    if (!/width: view\.tokens\.roundLabelWidth/.test(probe[1])) bad.push("fitProbe is not the label's width");
    if (!/wrapMode: Text\.WordWrap/.test(probe[1]) || /maximumLineCount/.test(probe[1])) bad.push("fitProbe does not wrap freely");
    if (!/text: view\.connectText/.test(probe[1])) bad.push("fitProbe does not measure connectText");
    if (!/font\.pixelSize: view\.tokens\.typeRoundLabel\n/.test(probe[1]) || !/font\.weight: view\.tokens\.weightBold/.test(probe[1])) bad.push("fitProbe is not at the label's font");
}
if (!/readonly property bool labelFits: fitProbe\.lineCount <= 2 && fitProbe\.contentWidth <= fitProbe\.width/.test(full)) bad.push("no labelFits from lineCount and contentWidth");
if (!full.includes('readonly property string heroConnectText: hero.labelFits ? connectText : i18n("Connect")')) bad.push("no heroConnectText fallback to Connect");
if (!full.includes('text: view.store.vpnState === "disconnected" ? view.heroConnectText : i18n("Disconnect")')) bad.push("the hero button does not say heroConnectText");
if (!full.includes('Accessible.name: view.connected ? i18n("Disconnect") : view.connectText')) bad.push("the popup switch lost its full name");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "hero button: \"Connect to <place>\" only when the fit check passes (hidden twin label), else \"Connect\"" $?

# The Reconnect tile's switch "Reconnect to my last country" runs novrin-vpn reconnect-last on|off;
# Auto-connect on open Wi-Fi is a switch on the Settings sheet.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
main = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
bad = []
tile = full.find('title: i18n("Reconnect to my last country")')
if tile < 0: bad.append("no tile titled Reconnect to my last country")
sw = re.search(r'Kit\.NovrinSwitch \{(?:(?!Kit\.NovrinSwitch).)*?Accessible\.name: i18n\("Reconnect to my last country"\)(.*?)\n                    \}', full, re.S)
if not sw: bad.append("no switch named Reconnect to my last country")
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
i, j = full.find("// --- Settings"), full.find('title: i18n("Auto-connect on open Wi-Fi")')
if not (0 <= i < j) or 'Accessible.name: i18n("Auto-connect on open Wi-Fi")' not in full[j:] or "view.store.setAutoconnect(want);" not in full[j:]:
    bad.append("Auto-connect on open Wi-Fi is not a switch on the Settings sheet")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "settings: the Reconnect tile's switch runs reconnect-last on|off; Auto-connect on the Settings sheet" $?

# The provider shown (Locations, Providers' "In use") follows last_provider when nothing is chosen
# here and nothing is connected, before the readiness guess: both Ready, last Surfshark -> Surfshark.
node - "${UI}" <<'JS'
const fs = require("fs");
const main = fs.readFileSync(process.argv[2] + "/main.qml", "utf8");
const full = fs.readFileSync(process.argv[2] + "/FullView.qml", "utf8");
const bad = [];
const m = main.match(/readonly property string shownProvider: ([\s\S]*?)\n    \/\//);
if (!m) bad.push("no shownProvider");
else {
    const shown = new Function("provider", "vpnStatus", "providers", "profiles", "return " + m[1]);
    const both = { nordvpn: "Ready", surfshark: "Ready" };
    [["", { provider: "none", last_provider: "surfshark" }, both, "surfshark"],
     ["", { provider: "none", last_provider: "nordvpn" }, both, "nordvpn"],
     ["", { provider: "nordvpn", last_provider: "surfshark" }, both, "nordvpn"],      // connected: the active one
     ["nordvpn", { provider: "none", last_provider: "surfshark" }, both, "nordvpn"],  // chosen here
     ["", { provider: "none", last_provider: "" }, { nordvpn: "Sign in needed", surfshark: "Ready" }, "surfshark"],
     ["", {}, both, "nordvpn"],
     // The last one only when it is ready: NordVPN not signed in, Surfshark with configs -> Surfshark;
     // Surfshark last without a config -> the readiness guess.
     ["", { provider: "none", last_provider: "nordvpn" }, { nordvpn: "Sign in needed", surfshark: "Ready" }, "surfshark"],
     ["", { provider: "none", last_provider: "surfshark" }, both, "nordvpn", []]]
        .forEach(([p, st, pr, want, prof = ["uk-lon"]]) => { const got = shown(p, st, pr, prof); if (got !== want) bad.push(`shownProvider("${p}", ${JSON.stringify(st)}) is ${got}, want ${want}`); });
}
if (!full.includes('text: view.chosen === "nordvpn" ? i18n("In use") : i18n("Use NordVPN")')
    || !full.includes('text: view.chosen === "surfshark" ? i18n("In use") : i18n("Use Surfshark")')
    || !full.includes("readonly property string chosen: store.shownProvider")) bad.push("In use does not follow the shown provider");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "providers: \"In use\" follows last_provider (both Ready, last Surfshark: Surfshark)" $?

# Locations marks the live server while connected or connecting on the provider shown (Surfshark:
# status server, the profile; NordVPN: status country against the list's name), else the place
# chosen here; never profiles[0] or Fastest by default. Fastest is hidden while searching.
node - "${UI}/FullView.qml" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const body = src.match(/function isMarked\(name\) \{[\s\S]*?\n    \}/)[0];
const place = n => n.replace(/_/g, " ");
const mk = (c, g, st, chosen, loc) => new Function("connected", "connecting", "st", "chosen", "store", "place", body + "; return isMarked;")(c, g, st, chosen, { location: loc }, place);
const bad = [];
const ss = { state: "connected", provider: "surfshark", server: "Germany – Berlin", country: "Germany" };
const nv = { state: "connected", provider: "nordvpn", server: "de1234.nordvpn.com", country: "United Kingdom" };
const cases = [
    [mk(true, false, ss, "surfshark", ""), "Germany – Berlin", true], [mk(true, false, ss, "surfshark", ""), "Australia – Sydney", false],
    [mk(true, false, ss, "surfshark", "uk-lon"), "uk-lon", false], [mk(false, true, ss, "surfshark", ""), "Germany – Berlin", true],
    [mk(true, false, nv, "nordvpn", ""), "United_Kingdom", true], [mk(true, false, nv, "nordvpn", ""), "", false],
    [mk(true, false, nv, "nordvpn", "Germany"), "Germany", false],
    [mk(true, false, ss, "nordvpn", "Germany"), "Germany", true],   // connected elsewhere: the choice here
    [mk(false, false, {}, "surfshark", ""), "Australia – Sydney", false], [mk(false, false, {}, "nordvpn", ""), "", false],
    [mk(false, false, {}, "nordvpn", "Spain"), "Spain", true]];
cases.forEach(([f, n, want], i) => { if (f(n) !== want) bad.push(`case ${i} (${n || "Fastest"}): ${f(n)}, want ${want}`); });
if (!src.includes("readonly property bool current: view.isMarked(modelData)")) bad.push("rows do not use isMarked");
if (!src.includes('view.chosen === "nordvpn" && q === "" ? [""].concat(hits) : hits')) bad.push("Fastest shown while searching");
bad.forEach(b => console.log("    " + b));
process.exit(bad.length ? 1 : 0);
JS
result "locations: the live server is marked while connected, else the choice here; no default mark; no Fastest while searching" $?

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
        'i18n("Open NordVPN")', 'view.readiness === "Sign in needed"', 'i18n("Add Surfshark config…")',
        'view.readiness === "Add a config"', 'i18n("Open Surfshark app")', 'i18n("Fastest")',
        'i18n("Get a config from your Surfshark account → Manual setup → WireGuard")',
        'https://my.surfshark.com/vpn/manual-setup/main', 'Qt.openUrlExternally(link)',
        'nameFilters: [i18n("WireGuard configs (*.conf)")]', 'i18n("Search countries")',
        'i18n("Disconnect")', 'i18n("Connect")', 'i18n("%1 · connected for %2"', 'text: "NordVPN"', 'text: "Surfshark"']
missing = [n for n in need if n not in src]
for m in missing: print("    missing", m)
sys.exit(0 if not missing else 1)
PY
result "wording and controls: kill switch, auto-connect, provider actions, Surfshark how-to, *.conf, Fastest" $?
# The Novrin look's fixed palette lives in one place, the kit's design tokens (kit/Tokens.qml).
palette_free=("${UI}"/*.qml)
for f in "${UI}"/kit/*.qml; do [[ "${f}" == */Tokens.qml ]] || palette_free+=("${f}"); done
! grep -nE '#[0-9a-fA-F]{3,8}\b|Qt\.(rgba?|hsla?|hsva?)\(|color:\s*"' "${palette_free[@]}"
result "colours: no hard-coded colour literals (the view and its kit) outside the kit's Tokens.qml" $?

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
        (("Connect", "Disconnect"), 'root.vpnState === "disconnected" ? root.quickConnect() : root.disconnect()'),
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
bad += check("location rows", *delegate(full, "model: locationsSheet.shown"))
bad += check("sheet close", *smallest(full, 'i18n("Close")', component(full, "Sheet")))
bad += check("message close", *smallest(full, 'i18n("Close")', component(full, "Message")))
if "focusRing" not in switch or not re.search(r"\b(visualFocus|activeFocus)\b", switch): bad.append("switch: no focus ring")
if not re.search(r'Shortcut \{[^}]*sequences?: [^\n]*(Escape|StandardKey\.Cancel)[^}]*onActivated: view\.page = 0', full, re.S):
    bad.append("Escape does not close an open sheet")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "keyboard: rail, Refresh, tiles, location rows and both close buttons take Tab, Enter and Space, are named, show the ring; Escape closes a sheet" $?

# Refresh: a rail button reads everything again (a NordVPN sign-in done in its app shows up); so does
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
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "wording: no protected, protection, secure, safe, anonymous, untraceable, military-grade or \"not private\" in the QML" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
