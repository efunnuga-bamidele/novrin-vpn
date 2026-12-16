// What /usr/bin/novrin-vpn prints, per mock state: the status keys of status(), the profiles' tab
// lines, and on the server PC server status and add-device (linux/bin/novrin-vpn documents each).
// States:
//   empty       no profiles yet, disconnected
//   off         disconnected, two profiles, Connect goes back to "Home"
//   connecting  profile Home, not up yet
//   connected   profile Home, up for 12 minutes
//   blocked     disconnected with the kill switch on (the attention state)
//   server      this PC is the server (server_mode=yes): on, a public name, two devices
//   server-local the server with no public name (devices connect at home only)
//   error       status fails (the service is not available)
.pragma library

const profiles = [["Home", "home.example.net:51820"], ["Mum's house", "203.0.113.24:51820"]];

function status(state) {
    const s = {
        state: "disconnected", profile: "", endpoint: "", since: "", killswitch: "off",
        autoconnect_untrusted: "on", reconnect_last: "on", profiles: String(state === "empty" ? 0 : profiles.length),
        last_profile: state === "empty" ? "" : "Home", server_mode: state.startsWith("server") ? "yes" : "no"
    };
    if (state === "connecting" || state === "connected") {
        s.state = state;
        s.profile = "Home";
        s.endpoint = profiles[0][1];
    }
    if (state === "connected") s.since = String(Math.floor(Date.now() / 1000) - 12 * 60);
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

function answer(state, source, fakeQr) {
    const a = argv(source);
    const ok = stdout => ({ "exit code": 0, "exit status": 0, stdout: stdout, stderr: "" });
    if (a[0] !== "novrin-vpn") return ok("");
    const cmd = a.slice(1).join(" ");
    if (cmd === "status")
        return state === "error" ? { "exit code": 1, "exit status": 1, stdout: "", stderr: "novrin-vpn: no service" }
            : ok(status(state));
    if (cmd === "profiles") {
        if (state === "empty" || state.startsWith("server")) return ok("");
        const up = state === "connecting" || state === "connected";
        return ok(profiles.map((p, i) => p.join("\t") + "\t" + (up && i === 0 ? "active" : "inactive")).join("\n") + "\n");
    }
    if (cmd === "server status")
        return ok("enabled=yes\nport=51820\nendpoint=" + (state === "server" ? "home.example.net:51820" : "") + "\ndevices=2\n");
    if (a[1] === "server" && a[2] === "add-device")
        return ok("conf=/home/me/.local/share/novrin-vpn/devices/" + a[3] + ".conf\nqr=" + fakeQr + "\n");
    return ok("");  // connect, disconnect, killswitch, forget-qr, …: nothing happens in a render
}
