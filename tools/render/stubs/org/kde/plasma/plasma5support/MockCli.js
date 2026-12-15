// What /usr/bin/novrin-vpn prints, per mock state: the status keys of status(), providers' tab lines,
// and the location lists (linux/bin/novrin-vpn documents each). States:
//   off         disconnected, kill switch off, Quick Connect goes back to Surfshark Germany – Berlin
//   connecting  Surfshark Germany – Berlin, not up yet
//   connected   Surfshark Germany – Berlin, up for 12 minutes
//   blocked     disconnected with the kill switch on (the red state)
//   error       status fails (the service is not available)
.pragma library

const nordCountries = ["Australia", "Austria", "Belgium", "Brazil", "Canada", "France", "Germany",
    "Italy", "Japan", "Netherlands", "Spain", "Sweden", "Switzerland", "United_Kingdom", "United_States"];
const surfsharkLocations = ["Australia – Sydney", "Canada – Toronto", "France – Paris", "Germany – Berlin",
    "Germany – Frankfurt", "Japan – Tokyo", "Netherlands – Amsterdam", "Spain – Madrid",
    "United Kingdom – London", "United States – New York", "uk-lon"];

function status(state) {
    const s = {
        state: "disconnected", provider: "none", server: "", country: "", ip: "", since: "",
        killswitch: "off", autoconnect_untrusted: "off", reconnect_last: "on", nordvpn: "installed-loggedin",
        surfshark_profiles: "2", last_provider: "surfshark", last_label: "Germany – Berlin"
    };
    if (state === "connecting" || state === "connected") {
        s.state = state;
        s.provider = "surfshark";
        s.server = "Germany – Berlin";
        s.country = "Germany";
    }
    if (state === "connected") {
        s.ip = "185.216.34.17";
        s.since = String(Math.floor(Date.now() / 1000) - 12 * 60);
    }
    if (state === "blocked") s.killswitch = "on";
    return Object.keys(s).map(k => k + "=" + s[k]).join("\n") + "\n";
}

// argv of a source: its single-quoted words (the trailing " #N" makes each source unique).
function argv(source) {
    const out = [];
    const re = /'((?:[^']|'\\'')*)'/g;
    let m;
    while ((m = re.exec(source)) !== null) out.push(m[1].replace(/'\\''/g, "'"));
    return out;
}

function answer(state, source) {
    const a = argv(source);
    const ok = stdout => ({ "exit code": 0, "exit status": 0, stdout: stdout, stderr: "" });
    if (a[0] !== "novrin-vpn") return ok("");
    const cmd = a.slice(1).join(" ");
    if (cmd === "status")
        return state === "error" ? { "exit code": 1, "exit status": 1, stdout: "", stderr: "novrin-vpn: no service" }
            : ok(status(state));
    if (cmd === "providers") return ok("nordvpn\tReady\nsurfshark\tReady\n");
    if (cmd === "countries nordvpn") return ok(nordCountries.join("\n") + "\n");
    if (cmd === "countries surfshark") return ok(surfsharkLocations.join("\n") + "\n");
    return ok("");  // connect, disconnect, killswitch, …: nothing happens in a render
}
