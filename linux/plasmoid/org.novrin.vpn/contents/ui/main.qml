// Novrin VPN: a system tray entry for "My VPN", the person's own WireGuard server (a home PC with
// Novrin Server): connect with one of its profiles (imported .conf files), and set the kill switch,
// auto-connect on open Wi-Fi and reconnecting to the last profile. On the server PC itself
// (status server_mode=yes) it shows the server and adds devices (a QR code to scan) instead.
// The work is done by /usr/bin/novrin-vpn, which prints key=value lines (status, server status) or
// tab-separated lines (profiles); this file runs it through the wrapper vpn only, and keeps the
// results. Status is read once when the plasmoid loads (for the tray icon's colour), when the popup
// opens, and while it is open every 5 s when connecting, otherwise every 30 s; never while closed.
// Opened on its own by `plasmawindowed org.novrin.vpn` (org.novrin.vpn.desktop, or the popup's
// Open Novrin VPN button, which runs it through openWindow); there it is a full app window.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property var vpnStatus: ({})       // novrin-vpn status
    property bool statusRead: false    // an answer has come (even an error)
    property string statusError: ""
    property var profiles: []          // novrin-vpn profiles: { name, endpoint, active }
    property var server: ({})          // novrin-vpn server status (server PC only)
    property string deviceQr: ""       // the QR image of the device just added; "" when none is shown
    property string deviceName: ""
    property string acting: ""         // a command in progress (its name), "" when none
    property string message: ""
    property bool messageOk: true
    property var pending: ({})         // source name -> function(answer)
    property int runs: 0

    readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application
    readonly property bool viewOpen: expanded || windowed
    // While our own connect runs the backend may not say "connecting" yet.
    readonly property string vpnState: acting === "connect" && vpnStatus.state !== "connected" ? "connecting"
        : (vpnStatus.state || "disconnected")
    readonly property bool blocked: vpnState === "disconnected" && vpnStatus.killswitch === "on"
    // This PC is the VPN server: no Connect here, Add a device instead.
    readonly property bool serverMode: vpnStatus.server_mode === "yes"
    readonly property bool canConnect: !serverMode && profiles.length > 0
    // The colour style (contents/config/main.xml): novrin, violet, emerald or ember.
    readonly property string colourStyle: Plasmoid.configuration.colourStyle || "novrin"

    Plasmoid.icon: vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"
    Plasmoid.status: blocked ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: i18n("VPN")
    toolTipSubText: serverMode ? i18n("This PC is your VPN server")
        : vpnState === "connected" ? i18n("Connected to %1", vpnStatus.profile || "")
        : vpnState === "connecting" ? i18n("Connecting…")
        : blocked ? i18n("Not connected. The kill switch is blocking the internet.")
        : i18n("Not connected")

    switchWidth: Kirigami.Units.gridUnit * 20
    switchHeight: Kirigami.Units.gridUnit * 20
    preferredRepresentation: windowed ? fullRepresentation : compactRepresentation

    // Green when connected, amber while connecting and when the kill switch blocks the internet (on,
    // and the VPN down: the view's attention state); the plain text colour when simply not connected.
    function iconColor(state, killswitch) {
        if (state === "connected") return Kirigami.Theme.positiveTextColor;
        if (state === "connecting") return Kirigami.Theme.neutralTextColor;
        if (killswitch === "on") return Kirigami.Theme.neutralTextColor;
        return Kirigami.Theme.textColor;
    }

    // Single-quote a value for the shell (the executable engine runs a command line).
    function sq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function run(argv, done) {
        runs += 1;
        const source = argv.map(sq).join(" ") + " #" + runs;  // unique per request
        pending[source] = done;
        shell.connectSource(source);
    }
    // The only ways a command is run: the wrapper vpn, and opening the window.
    function vpn(args, done) { run(["novrin-vpn"].concat(args), done); }
    // The popup's Open Novrin VPN button: the same plasmoid in its own window.
    function setColourStyle(name) { Plasmoid.configuration.colourStyle = name; }
    function openWindow() { run(["plasmawindowed", "org.novrin.vpn"], () => {}); }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            const done = root.pending[source];
            delete root.pending[source];
            disconnectSource(source);
            if (done) done({ code: data["exit code"], stdout: data["stdout"] || "", stderr: (data["stderr"] || "").trim() });
        }
    }

    function keyValues(text) {
        const out = {};
        text.split("\n").forEach(line => {
            const i = line.indexOf("=");
            if (i > 0) out[line.slice(0, i)] = line.slice(i + 1);
        });
        return out;
    }
    function lines(text) { return text.split("\n").map(l => l.trim()).filter(l => l !== ""); }

    // A profile line: NAME, host:port, active|inactive (tab-separated).
    function profileList(text) {
        return lines(text).map(l => l.split("\t")).filter(f => f[0] !== "")
            .map(f => ({ name: f[0], endpoint: f[1] || "", active: f[2] === "active" }));
    }
    function refreshServer() {
        vpn(["server", "status"], answer => root.server = answer.code === 0 ? keyValues(answer.stdout) : {});
    }
    // Status; the server's status too on the server PC (once status says so).
    function refreshStatus() {
        vpn(["status"], answer => {
            root.statusRead = true;
            root.statusError = answer.code === 0 ? "" : i18n("The VPN status could not be read.");
            root.vpnStatus = answer.code === 0 ? keyValues(answer.stdout) : {};
            if (root.serverMode) root.refreshServer();
        });
    }
    function refreshAll() {
        refreshStatus();
        vpn(["profiles"], answer => root.profiles = answer.code === 0 ? profileList(answer.stdout) : []);
    }

    // After a command: say how it went (a cancelled password prompt is 126/127), then read again.
    function finished(what, okText) {
        return answer => {
            root.acting = "";
            root.messageOk = answer.code === 0;
            root.message = answer.code === 0 ? okText
                : answer.code === 126 || answer.code === 127 ? i18n("%1 was not changed: permission was not given.", what)
                : (answer.stderr || i18n("%1 could not be changed.", what));
            refreshAll();
        };
    }
    function act(name) {
        if (acting !== "") return false;
        acting = name;
        message = "";
        return true;
    }

    // --- Connection ---
    // connect(""): the CLI picks (the last profile, else the only one); connect(name): that profile.
    function connect(name) {
        if (serverMode || !act("connect")) return;
        const done = answer => {
            root.acting = "";
            root.messageOk = answer.code === 0;
            root.message = answer.code === 0 ? "" : (answer.stderr || i18n("The VPN could not connect."));
            root.refreshAll();
        };
        if (name) vpn(["connect", name], done);
        else vpn(["connect"], done);
    }
    function disconnect() {
        if (!act("disconnect")) return;
        vpn(["disconnect"], finished(i18n("The VPN"), i18n("The VPN is disconnected.")));
    }

    // --- Profiles ---
    // On success, onImported(file) is called: FullView then asks whether to delete the original file.
    signal imported(string file)
    function importConfig(file) {
        if (!act("import")) return;
        vpn(["import", file], answer => {
            root.acting = "";
            root.messageOk = answer.code === 0;
            root.message = answer.code === 0 ? (answer.stdout.trim() || i18n("The profile was added."))
                : (answer.stderr || i18n("The profile could not be added."));
            root.refreshAll();
            if (answer.code === 0) root.imported(file);
        });
    }
    // Called only from the "Delete the original file?" dialog in FullView.
    function forgetFile(file) {
        if (!act("forget-file")) return;
        vpn(["forget-file", file], finished(i18n("The original file"), i18n("The original file was deleted.")));
    }
    // Called only from the remove confirmation dialog in FullView.
    function removeProfile(name) {
        if (!act("remove")) return;
        vpn(["remove", name], finished(i18n("The profile"), i18n("%1 was removed.", name)));
    }

    // --- Server PC: devices ---
    // add-device asks for the password (polkit) and prints conf=PATH and qr=PATH; the QR image
    // holds the device's private key, so forgetQr() deletes it once it has been scanned (Done).
    function addDevice(name) {
        if (!act("add-device")) return;
        vpn(["server", "add-device", name], answer => {
            root.acting = "";
            const out = keyValues(answer.stdout);
            root.messageOk = answer.code === 0 && (out.qr || "") !== "";
            root.message = root.messageOk ? ""
                : answer.code === 126 || answer.code === 127 ? i18n("The device was not added: permission was not given.")
                : deviceError(answer.stderr, name);
            root.deviceName = root.messageOk ? name : "";
            root.deviceQr = root.messageOk ? out.qr : "";
            root.refreshServer();
        });
    }
    // add-device's one stderr line, in plain words.
    function deviceError(err, name) {
        if (/not enabled/.test(err)) return i18n("The VPN server is turned off on this PC, so no device can be added.");
        if (/exists/.test(err)) return i18n("A device called %1 already exists. Pick another name.", name);
        if (/invalid name/.test(err)) return i18n("That name cannot be used. Use letters, numbers, dots, dashes and underscores, up to 32.");
        if (/could not write the device file/.test(err)) return i18n("The device file could not be saved in your home folder, so nothing was added. Check that your home folder is there and yours, then try again.");
        return err.replace(/^novrin-vpn: /, "") || i18n("The device could not be added.");
    }
    function forgetQr() {
        root.deviceQr = "";
        root.deviceName = "";
        vpn(["server", "forget-qr"], answer => {
            if (answer.code !== 0) {
                root.messageOk = false;
                root.message = answer.stderr || i18n("The QR code could not be deleted.");
            }
        });
    }

    // --- Kill switch, auto-connect, reconnect ---
    function setKillswitch(on) {
        if (!act("killswitch")) return;
        const done = finished(i18n("The kill switch"), on ? i18n("The internet is blocked whenever the VPN is not connected.")
                                                          : i18n("The internet works without the VPN again."));
        if (on) vpn(["killswitch", "on"], done);
        else vpn(["killswitch", "off"], done);
    }
    function setAutoconnect(on) {
        if (!act("autoconnect")) return;
        const done = finished(i18n("Auto-connect"), on ? i18n("The VPN will connect on open Wi-Fi networks.")
                                                     : i18n("The VPN will not connect on its own on open Wi-Fi."));
        if (on) vpn(["autoconnect-untrusted", "on"], done);
        else vpn(["autoconnect-untrusted", "off"], done);
    }
    function setReconnectLast(on) {
        if (!act("reconnect-last")) return;
        const done = finished(i18n("Reconnect to my last profile"), on ? i18n("Connect will go back to your last profile.")
                                                                    : i18n("Connect will use the profile you pick."));
        if (on) vpn(["reconnect-last", "on"], done);
        else vpn(["reconnect-last", "off"], done);
    }

    // While the popup is open: every 5 s while connecting, otherwise every 30 s. Closed: nothing runs.
    Timer {
        interval: root.vpnState === "connecting" ? 5 * 1000 : 30 * 1000
        repeat: true
        running: root.viewOpen
        onTriggered: root.refreshStatus()
    }
    onExpandedChanged: if (root.expanded) refreshAll()
    Component.onCompleted: refreshStatus()  // once, for the tray icon's colour

    // The tray icon's right-click menu (the tray builds it from these, after emitting
    // contextualActionsAboutToShow): open the window, Connect or Disconnect, and the kill switch.
    // Connect goes where the view's Connect goes (connect(""): the CLI picks the profile); it is
    // hidden on the server PC, which does not connect to itself.
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open Novrin VPN")
            icon.name: "network-vpn-symbolic"
            onTriggered: root.openWindow()
        },
        PlasmaCore.Action {
            text: root.vpnState === "disconnected" ? i18n("Connect") : i18n("Disconnect")
            icon.name: root.vpnState === "disconnected" ? "network-connect-symbolic" : "network-disconnect-symbolic"
            visible: !root.serverMode
            enabled: root.acting === "" && root.statusError === "" && (root.vpnState !== "disconnected" || root.canConnect)
            onTriggered: root.vpnState === "disconnected" ? root.connect("") : root.disconnect()
        },
        PlasmaCore.Action {
            text: root.vpnStatus.killswitch === "on" ? i18n("Kill switch: On") : i18n("Kill switch: Off")
            icon.name: "security-high-symbolic"
            checkable: true
            checked: root.vpnStatus.killswitch === "on"
            enabled: root.acting === "" && root.statusRead && root.statusError === ""
            onTriggered: root.setKillswitch(root.vpnStatus.killswitch !== "on")
        }
    ]
    // Read what the popup reads when it opens, so Connect knows the profiles;
    // the items update when the answers come.
    Connections {
        target: Plasmoid
        function onContextualActionsAboutToShow() { root.refreshAll(); }
    }

    compactRepresentation: MouseArea {
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded
        // A double click opens the app window; the first click's popup is closed again.
        onDoubleClicked: {
            root.expanded = false;
            root.openWindow();
        }
        Kirigami.Icon {
            anchors.fill: parent
            source: root.vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"
            active: parent.containsMouse
            isMask: true
            // Green connected, amber connecting or when the kill switch blocks the internet.
            color: root.iconColor(root.vpnState, root.vpnStatus.killswitch)
        }
    }

    fullRepresentation: FullView {
        store: root
        // In its own window: an app with a rail (64) beside its 1056x680 content. In the tray: a compact popup.
        Layout.preferredWidth: root.windowed ? 1120 : Kirigami.Units.gridUnit * 22
        Layout.preferredHeight: root.windowed ? 680 : implicitHeight
        Layout.minimumWidth: root.windowed ? Kirigami.Units.gridUnit * 52 : Kirigami.Units.gridUnit * 18
        Layout.minimumHeight: root.windowed ? Kirigami.Units.gridUnit * 34 : implicitHeight
    }
}
