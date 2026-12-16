// The Novrin VPN view, drawn with the Novrin kit in ./kit (one Tokens instance, passed to each
// component). In its own window (plasmawindowed) it is an app: a slim rail (Home, Profiles,
// Settings), the hero card, four tiles and the round Connect button; Profiles and Settings open as
// a sheet over a scrim. On the server PC (status server_mode=yes) Home shows the server instead,
// and the round button adds a device: a name, the password, then its QR code in a sheet until Done.
// In the tray popup it is compact: a status dot and line, Connect or Disconnect, and Open Novrin VPN.
// Deleting an imported file's original, removing a profile and adding a device each start only from
// their dialogs at the end of this file.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Templates as T
import QtQuick.Dialogs as QtDialogs
import org.kde.kirigami as Kirigami
import "kit" as Kit

Item {
    id: view
    property var store

    // The colour style is the plasmoid's colourStyle entry (Settings → Colour style).
    readonly property Kit.Tokens tokens: Kit.Tokens { style: view.store.colourStyle }
    readonly property bool appMode: store.windowed && width >= 720
    readonly property bool busy: store.acting !== ""
    readonly property var st: store.vpnStatus
    readonly property var srv: store.server
    readonly property bool serverMode: store.serverMode
    readonly property bool connected: store.vpnState === "connected"
    readonly property bool connecting: store.vpnState === "connecting"
    readonly property bool canConnect: store.canConnect
    readonly property bool noProfiles: store.statusRead && !serverMode && store.profiles.length === 0
    readonly property string emptyText: i18n("Add your home server: on your Novrin Server PC open Novrin VPN → Add a device, or import the .conf file it made.")
    // 0 Home, 1 Profiles, 2 Settings; the last two are sheets over Home.
    property int page: 0
    // The hero is the focus (it grows, the tiles tighten) while connecting, connected or picking a profile.
    readonly property bool heroFocus: connected || connecting || page === 1
    // The clock of "connected for mm:ss": a second hand while connected and shown; no command runs.
    property double clock: Date.now()
    // Shown: visible, in a window that is shown and not minimised. The kit's endless animations and
    // the clock run only then; the window reads everything again each time it is shown again. The
    // popup reads when it opens (main.qml).
    readonly property bool live: view.visible && Window.window !== null && Window.window.visible && Window.window.visibility !== Window.Minimized
    onLiveChanged: if (view.live && view.store.windowed) view.store.refreshAll()

    implicitHeight: compactColumn.implicitHeight + 2 * tokens.space4

    // In its own window (plasmawindowed) there is no "popup opened": read everything when shown.
    Component.onCompleted: if (store.windowed) store.refreshAll()

    Connections {
        target: view.store
        function onImported(file) {
            confirmForget.file = file;
            confirmForget.open();
        }
    }
    // Escape closes an open sheet; not while a dialog is over it (Escape is the dialog's then).
    Shortcut {
        sequence: "Escape"
        enabled: view.appMode && view.page !== 0 && view.store.deviceQr === "" && !confirmForget.visible && !confirmRemove.visible && !deviceNamePrompt.visible
        onActivated: view.page = 0
    }
    // The QR sheet: Escape is Done (the QR file is deleted).
    Shortcut {
        sequence: "Escape"
        enabled: view.appMode && view.store.deviceQr !== ""
        onActivated: view.store.forgetQr()
    }
    Timer {
        interval: 1000
        repeat: true
        running: view.live && view.connected && view.store.viewOpen
        onTriggered: view.clock = Date.now()
    }

    function img(name) { return Qt.resolvedUrl("../images/" + name + ".svg"); }
    // The host of host:port (an IPv6 host comes in brackets).
    function host(endpoint) {
        const v6 = (endpoint || "").match(/^\[(.*)\](:\d+)?$/);
        return v6 ? v6[1] : (endpoint || "").replace(/:\d+$/, "");
    }
    // The profile Connect would use: the last one, else the first.
    function nextProfile() {
        const names = store.profiles.map(p => p.name);
        return names.indexOf(st.last_profile || "") >= 0 ? st.last_profile : (names[0] || "");
    }
    function elapsed() {
        const since = parseInt(st.since || "", 10);
        if (isNaN(since)) return "";
        const s = Math.max(0, Math.floor(view.clock / 1000 - since));
        const two = n => (n < 10 ? "0" : "") + n;
        const h = Math.floor(s / 3600);
        return (h > 0 ? h + ":" + two(Math.floor(s / 60) % 60) : two(Math.floor(s / 60))) + ":" + two(s % 60);
    }
    function caption() {
        if (!store.statusRead) return i18n("Checking…");
        if (store.statusError !== "") return i18n("Status not available");
        if (serverMode) return i18n("This PC is your VPN server");
        if (connected) return i18n("Connected · %1", st.profile || "");
        if (connecting) return i18n("Connecting…");
        if (noProfiles) return i18n("No server added yet");
        return i18n("Not connected");
    }
    // Why Connect cannot be pressed; "" when nothing stands in the way.
    function hint() {
        if (store.statusError !== "") return i18n("The VPN service is not available right now, so the connection cannot be checked or changed.");
        if (noProfiles) return emptyText;
        return "";
    }
    // The server's public name, or why devices can only connect at home.
    function serverReach() {
        if (srv.enabled !== "yes") return i18n("The VPN server is turned off on this PC.");
        return (srv.endpoint || "") !== "" ? i18n("Devices reach it at %1", srv.endpoint)
            : i18n("No public name set — devices can only connect at home");
    }
    function devicesText() { return i18np("%1 device", "%1 devices", parseInt(srv.devices || "0", 10) || 0); }
    function toggleConnection() {
        if (store.vpnState === "disconnected") store.connect("");
        else store.disconnect();
    }
    function askDeviceName() {
        deviceField.text = "";
        deviceNamePrompt.open();
        deviceField.forceActiveFocus();
    }

    // --- Pieces ------------------------------------------------------------------------------
    component Line: Text {
        color: view.tokens.textPrimary
        font.family: view.tokens.fontFamily
        font.pixelSize: view.tokens.typeRow
        elide: Text.ElideRight
    }
    component Note: Line {
        color: view.tokens.textSecondary
        font.pixelSize: view.tokens.typeCaption
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }
    // A rounded button: the accent gradient when primary, glass otherwise.
    // A colour style's swatch (Settings): its accent; the chosen one sits on the style's selected fill.
    component Swatch: T.AbstractButton {
        id: swatch
        property string styleName
        readonly property bool selected: view.tokens.style === styleName
        implicitWidth: view.tokens.tapTarget + 4
        implicitHeight: implicitWidth
        focusPolicy: Qt.StrongFocus
        hoverEnabled: true
        Accessible.role: Accessible.RadioButton
        Accessible.name: text
        Accessible.checkable: true
        Accessible.checked: selected
        Keys.onReturnPressed: swatch.clicked()
        Keys.onEnterPressed: swatch.clicked()
        onClicked: view.store.setColourStyle(styleName)
        background: Rectangle {
            radius: view.tokens.radiusButton
            color: swatch.selected ? view.tokens.selectedFill : swatch.hovered ? view.tokens.chipFill : view.tokens.transparent
            border.width: swatch.visualFocus ? 2 : swatch.selected ? 1 : 0
            border.color: swatch.visualFocus ? view.tokens.focusRing : view.tokens.chipBorder
            Kit.Fill {
                anchors.centerIn: parent
                width: 26
                height: 26
                radius: 13
                angle: 135
                colors: view.tokens.styles[swatch.styleName].accent
            }
            Rectangle {
                anchors.centerIn: parent
                width: 32
                height: 32
                radius: 16
                visible: swatch.selected
                color: view.tokens.transparent
                border.width: 2
                border.color: view.tokens.white
            }
        }
    }
    component PillButton: T.AbstractButton {
        id: pill
        property bool primary: false
        implicitHeight: 36
        implicitWidth: pillLabel.implicitWidth + 2 * view.tokens.space4
        hoverEnabled: true
        opacity: enabled ? 1 : 0.45
        Accessible.role: Accessible.Button
        Accessible.name: text
        background: Item {
            Kit.Fill {
                anchors.fill: parent
                visible: pill.primary
                radius: view.tokens.radiusButton
                angle: 135
                colors: view.tokens.accentGradient
            }
            Rectangle {
                anchors.fill: parent
                visible: !pill.primary
                radius: view.tokens.radiusButton
                color: pill.hovered ? view.tokens.chipBorder : view.tokens.chipFill
                border.color: view.tokens.chipBorder
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -2
                radius: view.tokens.radiusButton + 2
                color: view.tokens.transparent
                border.color: view.tokens.focusRing
                border.width: 2
                visible: pill.visualFocus
            }
        }
        contentItem: Line {
            id: pillLabel
            text: pill.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: view.tokens.white
            font.weight: view.tokens.weightSemi
        }
    }
    // What happened after a change; closed with its cross.
    component Message: RowLayout {
        visible: view.store.message !== ""
        spacing: view.tokens.space2
        Kit.StatusDot {
            tokens: view.tokens
            status: view.store.messageOk ? "ok" : "attn"
        }
        Note {
            Layout.fillWidth: true
            text: view.store.message
            maximumLineCount: 3
            elide: Text.ElideRight
        }
        T.AbstractButton {
            id: messageClose
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
            hoverEnabled: true
            Accessible.role: Accessible.Button
            Accessible.name: i18n("Close")
            Keys.onReturnPressed: messageClose.clicked()
            Keys.onEnterPressed: messageClose.clicked()
            onClicked: view.store.message = ""
            background: Rectangle {
                radius: view.tokens.radiusRow
                color: messageClose.hovered ? view.tokens.chipFill : view.tokens.transparent
                border.width: messageClose.visualFocus ? 2 : 0
                border.color: view.tokens.focusRing
            }
            contentItem: Item {
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    source: "dialog-close"
                    isMask: true
                    color: view.tokens.textTertiary
                }
            }
        }
    }
    // A button of the rail: a 40px rounded square with an icon, the accent bar at its left when selected.
    component RailButton: T.AbstractButton {
        id: railButton
        property bool selected: false
        implicitWidth: 64
        implicitHeight: 40
        hoverEnabled: true
        Accessible.role: Accessible.Button
        Accessible.name: text
        Keys.onReturnPressed: railButton.clicked()
        Keys.onEnterPressed: railButton.clicked()
        background: Item {
            Kit.Fill {
                x: 0
                y: 10
                width: 3
                height: 20
                radius: 1.5
                visible: railButton.selected
                colors: view.tokens.accentGradient
            }
            Rectangle {
                x: 12
                width: 40
                height: 40
                radius: view.tokens.radiusButton
                color: railButton.selected ? view.tokens.chipFill
                    : railButton.hovered ? view.tokens.glassBottom : view.tokens.transparent
            }
            Rectangle {  // the focus ring
                x: 10
                y: -2
                width: 44
                height: 44
                radius: view.tokens.radiusButton + 2
                color: view.tokens.transparent
                border.width: 2
                border.color: view.tokens.focusRing
                visible: railButton.visualFocus
            }
        }
        contentItem: Item {
            Kirigami.Icon {
                x: 22
                y: 10
                width: 20
                height: 20
                source: railButton.icon.name
                isMask: true
                color: railButton.selected ? view.tokens.textPrimary : view.tokens.textTertiary
            }
        }
    }
    // A row of a sheet: a title and a line under it, something at the right (a switch, a value).
    component SheetRow: Item {
        id: sheetRow
        property string title
        property string subtitle
        property string value
        default property alias trailing: rowTrailing.data
        width: parent ? parent.width : 0
        implicitHeight: Math.max(56, rowText.implicitHeight + 2 * view.tokens.space3)
        ColumnLayout {
            id: rowText
            anchors.left: parent.left
            anchors.right: rowTrailing.left
            anchors.rightMargin: view.tokens.space3
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Line {
                Layout.fillWidth: true
                text: sheetRow.title
                font.pixelSize: view.tokens.typeBodySmall
                font.weight: view.tokens.weightSemi
            }
            Note {
                Layout.fillWidth: true
                visible: text !== ""
                text: sheetRow.subtitle
            }
        }
        Row {
            id: rowTrailing
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: view.tokens.space2
            Line {
                visible: sheetRow.value !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: sheetRow.value
                color: view.tokens.textSecondary
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: view.tokens.hairline
        }
    }
    // A sheet over Home: a scrim (a click on it closes), a 480-wide panel with a title and a close cross.
    // Closing asks closeRequested(): back to Home, and whatever the sheet adds.
    component Sheet: Item {
        id: sheet
        signal closeRequested()
        onCloseRequested: view.page = 0
        property string title
        property bool open
        property real bodyHeight: 512
        default property alias body: sheetBody.data
        anchors.fill: parent
        visible: opacity > 0
        opacity: open ? 1 : 0
        onOpenChanged: if (open) closeButton.forceActiveFocus()
        Behavior on opacity { NumberAnimation { duration: view.tokens.durationFade; easing.type: Easing.OutCubic } }
        Rectangle {
            anchors.fill: parent
            color: view.tokens.scrim
            MouseArea { anchors.fill: parent; onClicked: sheet.closeRequested() }
        }
        Item {
            id: panel
            width: 480
            height: Math.min(580, sheet.height - 2 * view.tokens.gutter, sheet.bodyHeight + 92)
            anchors.centerIn: parent
            MouseArea { anchors.fill: parent }  // clicks on the panel stay on it
            Kit.Fill {
                anchors.fill: parent
                radius: view.tokens.radiusSheet
                angle: 165
                colors: view.tokens.heroOff
                glow: view.tokens.heroOffGlow
                glowX: 0.1
                glowY: 0
                glowRadius: 0.8
            }
            Rectangle {
                anchors.fill: parent
                radius: view.tokens.radiusSheet
                color: view.tokens.transparent
                border.color: view.tokens.glassBorder
            }
            Line {
                x: view.tokens.space5
                y: view.tokens.space5
                width: panel.width - 2 * view.tokens.space5 - 40
                text: sheet.title
                font.pixelSize: view.tokens.typeHeadline
                font.weight: view.tokens.weightBold
            }
            T.AbstractButton {
                id: closeButton
                x: panel.width - view.tokens.space4 - width
                y: view.tokens.space4
                width: 36
                height: 36
                hoverEnabled: true
                Accessible.role: Accessible.Button
                Accessible.name: i18n("Close")
                Keys.onReturnPressed: closeButton.clicked()
                Keys.onEnterPressed: closeButton.clicked()
                onClicked: sheet.closeRequested()
                background: Rectangle {
                    radius: view.tokens.radiusButton
                    color: closeButton.hovered ? view.tokens.chipFill : view.tokens.transparent
                    border.width: closeButton.visualFocus ? 2 : 0
                    border.color: view.tokens.focusRing
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        source: "window-close"
                        isMask: true
                        color: view.tokens.textSecondary
                    }
                }
            }
            Item {
                id: sheetBody
                x: view.tokens.space5
                y: 68
                width: panel.width - 2 * view.tokens.space5
                height: panel.height - 68 - view.tokens.space5
                clip: true
            }
        }
    }

    // ===== Tray popup: compact ==========================================================
    Item {
        anchors.fill: parent
        visible: !view.appMode
        Kit.NovrinBackdrop { anchors.fill: parent; tokens: view.tokens; live: view.live }
        ColumnLayout {
            id: compactColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: view.tokens.space4
            spacing: view.tokens.space3
            RowLayout {
                Layout.fillWidth: true
                spacing: view.tokens.space3
                Kit.StatusDot {
                    tokens: view.tokens
                    size: 10
                    status: view.connected || (view.serverMode && view.srv.enabled === "yes") ? "ok"
                        : view.connecting ? "connecting"
                        : view.store.blocked || view.store.statusError !== "" ? "attn" : "off"
                    pulse: view.connecting
                    live: view.live
                }
                // The state, then the profile and its exit (or the server), then (connected) how long.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Line {
                        Layout.fillWidth: true
                        text: view.connected ? i18n("Connected") : view.caption()
                        font.pixelSize: view.tokens.typeBody
                        font.weight: view.tokens.weightBold
                    }
                    Line {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: !view.store.statusRead || view.store.statusError !== "" ? ""
                            : view.serverMode ? view.devicesText()
                            : view.connected || view.connecting ? i18n("%1 · exit %2", view.st.profile || "", view.host(view.st.endpoint))
                            : view.nextProfile() !== "" ? i18n("Profile: %1", view.nextProfile()) : ""
                        color: view.tokens.textSecondary
                    }
                    Line {
                        Layout.fillWidth: true
                        visible: view.connected
                        text: i18n("WireGuard · %1", view.elapsed())
                        color: view.tokens.textTertiary
                        font.pixelSize: view.tokens.typeCaption
                    }
                }
                PillButton {
                    visible: !view.serverMode
                    primary: view.store.vpnState === "disconnected"
                    text: view.store.vpnState === "disconnected" ? i18n("Connect") : i18n("Disconnect")
                    enabled: !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                    onClicked: view.toggleConnection()
                }
            }
            Note {
                Layout.fillWidth: true
                visible: text !== ""
                text: view.serverMode ? view.serverReach()
                    : view.store.blocked ? i18n("The kill switch is blocking the internet until the VPN connects.") : view.hint()
            }
            Message { Layout.fillWidth: true }
            PillButton {
                Layout.fillWidth: true
                text: i18n("Open Novrin VPN")
                onClicked: {
                    view.store.openWindow();
                    view.store.expanded = false;
                }
            }
        }
    }

    // ===== Window: the app ==============================================================
    Item {
        id: app
        anchors.fill: parent
        visible: view.appMode
        Kit.NovrinBackdrop { anchors.fill: parent; tokens: view.tokens; live: view.live; animated: view.appMode }

        // --- Rail: the app's icon, then Home, Profiles and Settings; Refresh at the bottom -----
        Item {
            id: rail
            width: 64
            height: parent.height
            Rectangle {
                anchors.fill: parent
                color: view.tokens.glassBottom
            }
            Rectangle {
                anchors.right: parent.right
                width: 1
                height: parent.height
                color: view.tokens.hairline
            }
            Kirigami.Icon {
                x: 12
                y: view.tokens.space5
                width: 40
                height: 40
                source: "org.novrin.vpn"
                fallback: "network-vpn"
            }
            Column {
                y: 96
                width: parent.width
                spacing: view.tokens.space2
                Repeater {
                    model: [{ page: 0, title: i18n("Home"), icon: "go-home" },
                            { page: 1, title: i18n("Profiles"), icon: "view-list-details" },
                            { page: 2, title: i18n("Settings"), icon: "configure" }]
                    delegate: RailButton {
                        required property var modelData
                        width: rail.width
                        text: modelData.title
                        icon.name: modelData.icon
                        selected: view.page === modelData.page
                        onClicked: view.page = modelData.page
                    }
                }
            }
            // Reads everything again: status, profiles and, on the server PC, the server.
            RailButton {
                y: rail.height - height - view.tokens.space5
                width: rail.width
                text: i18n("Refresh")
                icon.name: "view-refresh"
                onClicked: view.store.refreshAll()
            }
        }

        // --- Home: hero, tiles, the round button ---------------------------------------------
        Item {
            id: home
            x: rail.width
            width: parent.width - rail.width
            height: parent.height
            readonly property real gutter: view.tokens.gutter
            property real gap: view.heroFocus ? view.tokens.tileGapTight : view.tokens.tileGap
            // Layout moves: the §9 spring.
            Behavior on gap { NumberAnimation { duration: view.tokens.durationLayout; easing.type: view.tokens.easeSpring; easing.overshoot: view.tokens.springOvershoot } }

            Kit.HeroCard {
                id: heroCard
                live: view.live
                x: home.gutter
                y: home.gutter
                width: home.width - 2 * home.gutter
                height: view.tokens.heroHeight + (view.heroFocus ? view.tokens.heroGrow : 0)
                Behavior on height { NumberAnimation { duration: view.tokens.durationLayout; easing.type: view.tokens.easeSpring; easing.overshoot: view.tokens.springOvershoot } }
                tokens: view.tokens
                mode: view.connected ? "connected" : view.connecting ? "connecting" : "off"
                overline: view.serverMode ? i18n("Server") : view.connected ? i18n("Connected") : view.connecting ? i18n("Connecting") : i18n("Off")
                headline: view.caption()
                // The hint (long) goes in the subline, which wraps; the detail line does not.
                subline: !view.store.statusRead ? ""
                    : view.hint() !== "" ? view.hint()
                    : view.serverMode ? view.serverReach()
                    : view.connected || view.connecting ? i18n("Exit: %1", view.host(view.st.endpoint))
                    : view.nextProfile() !== "" ? i18n("Profile: %1", view.nextProfile()) : ""
                detail: view.serverMode ? (view.srv.enabled === "yes" ? i18n("%1 · added with Add a device", view.devicesText()) : "")
                    : view.connected ? i18n("WireGuard · connected for %1", view.elapsed())
                    : view.connecting ? ""
                    : view.store.blocked ? i18n("The kill switch is blocking the internet until the VPN connects.")
                    : ""
                // While connecting: the two steps, the first done once the service says it is connecting.
                Column {
                    visible: view.connecting
                    spacing: view.tokens.space2
                    Repeater {
                        model: [i18n("Reaching your server"), i18n("Starting the tunnel")]
                        delegate: Rectangle {
                            id: step
                            required property string modelData
                            required property int index
                            readonly property bool done: index === 0 && view.st.state === "connecting"
                            readonly property bool current: index === 0 ? !done : view.st.state === "connecting"
                            width: 300
                            height: 32
                            radius: view.tokens.radiusRow
                            color: view.tokens.heroStepFill
                            Kit.StatusDot {
                                x: 16
                                anchors.verticalCenter: parent.verticalCenter
                                tokens: view.tokens
                                status: step.done ? "ok" : step.current ? "connecting" : "waiting"
                                pulse: step.current
                                live: view.live
                            }
                            Line {
                                x: 40
                                anchors.verticalCenter: parent.verticalCenter
                                text: step.modelData
                                font.pixelSize: view.tokens.typeBodySmall
                            }
                        }
                    }
                }
            }

            // Tiles, 2 by 2: "profiles kill / auto reconnect"; on the server PC one row of three.
            Item {
                id: tiles
                x: home.gutter
                y: heroCard.y + heroCard.height + home.gap
                width: home.width - 2 * home.gutter
                height: Math.max(220, actionBar.y - y - view.tokens.space2)
                readonly property real cell: (width - home.gap) / 2
                readonly property real row: (height - home.gap) / 2
                visible: !view.serverMode

                Kit.GlassTile {
                    x: 0; y: 0
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    interactive: true
                    title: i18n("Profiles")
                    emblem: view.img("emblem-key")
                    status: view.store.profiles.length > 0 ? i18np("%1 profile", "%1 profiles", view.store.profiles.length) : i18n("None yet")
                    statusKind: view.store.profiles.length > 0 ? "ok" : "attn"
                    statusLarge: true
                    onClicked: view.page = 1
                }
                Kit.GlassTile {
                    x: tiles.cell + home.gap; y: 0
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("Kill switch")
                    emblem: view.img("emblem-kill-switch")
                    status: view.store.blocked ? i18n("Blocking the internet") : i18n("Blocks the internet if the tunnel drops")
                    statusRightMargin: view.tokens.switchWidth + view.tokens.space3
                    statusKind: view.store.blocked ? "attn" : ""
                    Kit.NovrinSwitch {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        tokens: view.tokens
                        Accessible.name: i18n("Kill switch")
                        checked: view.st.killswitch === "on"
                        enabled: !view.busy
                        onToggled: {
                            const want = checked;
                            checked = Qt.binding(() => view.st.killswitch === "on");
                            view.store.setKillswitch(want);
                        }
                    }
                }
                Kit.GlassTile {
                    x: 0; y: tiles.row + home.gap
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("Auto-connect on open Wi-Fi")
                    emblem: view.img("emblem-power")
                    status: i18n("Connects on Wi-Fi without a password")
                    statusRightMargin: view.tokens.switchWidth + view.tokens.space3
                    Kit.NovrinSwitch {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        tokens: view.tokens
                        Accessible.name: i18n("Auto-connect on open Wi-Fi")
                        checked: view.st.autoconnect_untrusted === "on"
                        enabled: !view.busy
                        onToggled: {
                            const want = checked;
                            checked = Qt.binding(() => view.st.autoconnect_untrusted === "on");
                            view.store.setAutoconnect(want);
                        }
                    }
                }
                Kit.GlassTile {
                    x: tiles.cell + home.gap; y: tiles.row + home.gap
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("Reconnect to my last profile")
                    emblem: view.img("emblem-refresh")
                    status: view.st.last_profile ? i18n("Last: %1", view.st.last_profile) : i18n("Nothing yet")
                    statusRightMargin: view.tokens.switchWidth + view.tokens.space3
                    Kit.NovrinSwitch {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        tokens: view.tokens
                        Accessible.name: i18n("Reconnect to my last profile")
                        checked: view.st.reconnect_last === "on"
                        enabled: !view.busy
                        onToggled: {
                            const want = checked;
                            checked = Qt.binding(() => view.st.reconnect_last === "on");
                            view.store.setReconnectLast(want);
                        }
                    }
                }
            }
            // The server PC: on or off, its public name, how many devices.
            Row {
                x: home.gutter
                y: tiles.y + (tiles.height - tiles.row) / 2  // one row, centred in the tiles' room
                spacing: home.gap
                visible: view.serverMode
                readonly property real cell: (tiles.width - 2 * home.gap) / 3
                Kit.GlassTile {
                    width: parent.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("VPN server")
                    emblem: view.img("emblem-power")
                    status: view.srv.enabled === "yes" ? i18n("On") : view.srv.enabled === "no" ? i18n("Off") : i18n("Checking…")
                    statusKind: view.srv.enabled === "yes" ? "ok" : view.srv.enabled === "no" ? "attn" : "unknown"
                    statusLarge: true
                }
                Kit.GlassTile {
                    width: parent.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("Public name")
                    emblem: view.img("emblem-location")
                    status: (view.srv.endpoint || "") !== "" ? view.srv.endpoint : i18n("Not set: home only")
                    statusKind: (view.srv.endpoint || "") !== "" ? "ok" : "attn"
                }
                Kit.GlassTile {
                    width: parent.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("Devices")
                    emblem: view.img("emblem-key")
                    status: view.devicesText()
                    statusLarge: true
                }
            }

            // The action bar: the round button, centred; what happened after a change at its left.
            Item {
                id: actionBar
                anchors.bottom: parent.bottom
                width: parent.width
                height: 128
                Message {
                    x: home.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    width: (parent.width - hero.width) / 2 - 2 * home.gutter
                }
                // Connect or Disconnect; on the server PC, Add a device (no Connect there).
                Kit.RoundAction {
                    id: hero
                    live: view.live
                    anchors.centerIn: parent
                    tokens: view.tokens
                    mode: view.serverMode ? "idle" : view.connected ? "connected" : view.connecting ? "connecting" : "idle"
                    progress: view.serverMode ? 0 : view.connected ? 1 : view.connecting ? (view.st.state === "connecting" ? 0.62 : 0.3) : 0
                    text: view.serverMode ? i18n("Add a device") : view.store.vpnState === "disconnected" ? i18n("Connect") : i18n("Disconnect")
                    enabled: view.serverMode ? !view.busy && view.srv.enabled === "yes"
                        : !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                    onClicked: view.serverMode ? view.askDeviceName() : view.toggleConnection()
                }
            }
        }

        // --- Profiles -----------------------------------------------------------------------
        Sheet {
            id: profilesSheet
            title: i18n("Profiles")
            open: view.page === 1
            RowLayout {
                id: profilesHead
                width: parent.width
                spacing: view.tokens.space2
                Note {
                    Layout.fillWidth: true
                    text: i18n("Each profile is a .conf file made by your Novrin Server PC.")
                }
                PillButton {
                    text: i18n("Import…")
                    enabled: !view.busy
                    onClicked: configPicker.open()
                }
            }
            Note {
                y: profilesHead.height + view.tokens.space4
                width: parent.width
                visible: view.store.profiles.length === 0
                text: view.emptyText
            }
            ListView {
                y: profilesHead.height + view.tokens.space3
                width: parent.width
                height: parent.height - y
                clip: true
                spacing: 2
                model: view.store.profiles
                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool current: modelData.active && (view.connected || view.connecting)
                    readonly property bool canPick: !view.busy && !view.serverMode && view.store.vpnState === "disconnected"
                    function pick() { if (row.canPick) view.store.connect(row.modelData.name); }
                    width: ListView.view.width
                    height: 52
                    radius: view.tokens.radiusRow
                    color: current ? view.tokens.chipFill : rowHover.hovered ? view.tokens.glassBottom : view.tokens.transparent
                    activeFocusOnTab: true
                    Accessible.role: Accessible.ListItem
                    Accessible.name: row.current ? i18n("%1, connected", rowName.text) : rowName.text
                    Accessible.selected: row.current
                    Accessible.onPressAction: row.pick()
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            event.accepted = true;
                            row.pick();
                        }
                    }
                    onActiveFocusChanged: if (activeFocus) ListView.view.positionViewAtIndex(index, ListView.Contain)
                    HoverHandler { id: rowHover }
                    Rectangle {  // the focus ring, inside the row (the list clips)
                        anchors.fill: parent
                        radius: view.tokens.radiusRow
                        color: view.tokens.transparent
                        border.width: 2
                        border.color: view.tokens.focusRing
                        visible: row.activeFocus
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: view.tokens.space3
                        anchors.rightMargin: view.tokens.space2
                        spacing: view.tokens.space3
                        Kit.StatusDot {
                            tokens: view.tokens
                            status: row.current ? "ok" : "off"
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Line {
                                id: rowName
                                Layout.fillWidth: true
                                text: row.modelData.name
                                font.weight: row.current ? view.tokens.weightBold : view.tokens.weightSemi
                            }
                            Line {
                                Layout.fillWidth: true
                                text: row.modelData.endpoint
                                color: view.tokens.textTertiary
                                font.pixelSize: view.tokens.typeCaption
                            }
                        }
                        PillButton {
                            visible: row.canPick || view.busy && !row.current && !view.serverMode
                            implicitHeight: 30
                            primary: true
                            text: i18n("Connect")
                            enabled: row.canPick
                            onClicked: row.pick()
                        }
                        PillButton {
                            implicitHeight: 30
                            text: i18n("Remove…")
                            enabled: !view.busy && !row.current
                            onClicked: {
                                confirmRemove.profile = row.modelData.name;
                                confirmRemove.open();
                            }
                        }
                    }
                }
            }
        }

        // --- Settings -----------------------------------------------------------------------
        Sheet {
            title: i18n("Settings")
            open: view.page === 2
            bodyHeight: settingsColumn.implicitHeight
            Flickable {
                anchors.fill: parent
                contentHeight: settingsColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: settingsColumn
                    width: parent.width
                    // The switches are Home's tiles; here, where the profiles are and what this is.
                    SheetRow {
                        title: i18n("Profiles")
                        subtitle: i18n("Import or remove the files from your server")
                        PillButton {
                            text: i18n("Open")
                            onClicked: view.page = 1
                        }
                    }
                    SheetRow {
                        id: styleRow
                        title: i18n("Colour style")
                        subtitle: styleRow.names[view.tokens.style] || styleRow.names.novrin
                        readonly property var names: ({ novrin: i18n("Novrin"), violet: i18n("Violet"), emerald: i18n("Emerald"), ember: i18n("Ember") })
                        Repeater {
                            model: view.tokens.styleNames
                            delegate: Swatch {
                                required property string modelData
                                styleName: modelData
                                text: styleRow.names[modelData]
                            }
                        }
                    }
                    SheetRow {
                        title: i18n("About")
                        subtitle: i18n("Novrin VPN connects you to your own Novrin Server, at home or away")
                    }
                }
            }
        }

        // --- A device just added: its QR code, until Done (which deletes it) -----------------
        Sheet {
            title: i18n("Add %1", view.store.deviceName)
            open: view.store.deviceQr !== ""
            bodyHeight: qrColumn.implicitHeight
            onCloseRequested: view.store.forgetQr()
            ColumnLayout {
                id: qrColumn
                width: parent.width
                spacing: view.tokens.space3
                Rectangle {  // the code on white, as a phone's camera reads it best
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 280
                    Layout.preferredHeight: 280
                    radius: view.tokens.radiusRow
                    color: view.tokens.white
                    Image {
                        anchors.fill: parent
                        anchors.margins: view.tokens.space3
                        source: view.store.deviceQr !== "" ? "file://" + encodeURI(view.store.deviceQr) : ""
                        fillMode: Image.PreserveAspectFit
                        smooth: false
                        cache: false
                        Accessible.role: Accessible.Graphic
                        Accessible.name: i18n("QR code for %1", view.store.deviceName)
                    }
                }
                Line {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: i18n("Scan this with Novrin VPN on your phone")
                    font.pixelSize: view.tokens.typeBody
                    font.weight: view.tokens.weightBold
                }
                Note {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: i18n("The code holds the device's key, so it is deleted when you press Done.")
                }
                Note {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: i18n("The device's setup file stays in ~/.local/share/novrin-server/wireguard/%1.conf. Delete it once the phone has it.", view.store.deviceName)
                }
                PillButton {
                    Layout.alignment: Qt.AlignHCenter
                    primary: true
                    text: i18n("Done")
                    onClicked: view.store.forgetQr()
                }
            }
        }
    }

    // Picks a profile file (.conf) made by the Novrin Server PC.
    QtDialogs.FileDialog {
        id: configPicker
        title: i18n("Import a profile")
        nameFilters: [i18n("WireGuard configs (*.conf)")]
        onAccepted: view.store.importConfig(decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, "")))
    }

    // The only place an imported file's original is deleted: after a successful import, when the person agrees.
    Kirigami.PromptDialog {
        id: confirmForget
        property string file: ""
        title: i18n("Delete the original file?")
        subtitle: i18n("It contains your private key.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Keep it")
                icon.name: "dialog-cancel"
                onTriggered: confirmForget.reject()
            },
            Kirigami.Action {
                text: i18n("Delete")
                icon.name: "edit-delete"
                enabled: !view.busy
                onTriggered: confirmForget.accept()
            }
        ]
        onAccepted: if (confirmForget.file !== "") view.store.forgetFile(confirmForget.file)
    }

    // The only place a profile is removed: after the person confirms it.
    Kirigami.PromptDialog {
        id: confirmRemove
        property string profile: ""
        title: i18n("Remove %1?", confirmRemove.profile)
        subtitle: i18n("To use it again, import its file again.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirmRemove.reject()
            },
            Kirigami.Action {
                text: i18n("Remove")
                icon.name: "edit-delete-remove"
                enabled: !view.busy
                onTriggered: confirmRemove.accept()
            }
        ]
        onAccepted: if (confirmRemove.profile !== "") view.store.removeProfile(confirmRemove.profile)
    }

    // The only place a device is added (server PC): its name, then the password prompt, then its QR code.
    Kirigami.PromptDialog {
        id: deviceNamePrompt
        title: i18n("Add a device")
        standardButtons: Kirigami.Dialog.NoButton
        ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: i18n("A name you will recognise, like Phone. Letters, numbers, dots, dashes and underscores; up to 32. Your password is asked for next.")
            }
            QQC2.TextField {
                id: deviceField
                Layout.fillWidth: true
                placeholderText: i18n("Phone")
                Accessible.name: i18n("Device name")
                validator: RegularExpressionValidator { regularExpression: /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,31}$/ }
                onAccepted: if (acceptableInput) deviceNamePrompt.accept()
            }
        }
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: deviceNamePrompt.reject()
            },
            Kirigami.Action {
                text: i18n("Make its QR code")
                icon.name: "list-add"
                enabled: !view.busy && deviceField.acceptableInput
                onTriggered: deviceNamePrompt.accept()
            }
        ]
        onAccepted: if (deviceField.acceptableInput) view.store.addDevice(deviceField.text)
    }
}
