// The Novrin VPN view, drawn with the Novrin kit in ./kit (one Tokens instance, passed to each
// component). In its own window (plasmawindowed) it is an app: a slim rail (Home, Locations,
// Settings), the hero card, six tiles and the round Connect button; Locations, Providers and
// Settings open as a sheet over a scrim. In the tray popup it is compact: a status dot and line,
// Connect or Disconnect, and Open Novrin VPN. Deleting a downloaded Surfshark config and removing
// a Surfshark location each start only from their confirmation dialogs at the end of this file.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Dialogs as QtDialogs
import org.kde.kirigami as Kirigami
import "kit" as Kit

Item {
    id: view
    property var store

    readonly property Kit.Tokens tokens: Kit.Tokens {}
    readonly property bool appMode: store.windowed && width >= 720
    readonly property bool busy: store.acting !== ""
    readonly property var st: store.vpnStatus
    readonly property bool connected: store.vpnState === "connected"
    readonly property bool connecting: store.vpnState === "connecting"
    readonly property string chosen: store.shownProvider
    readonly property string readiness: store.providers[chosen] || ""
    readonly property bool canConnect: store.canConnect
    // Quick Connect's word: where it goes back to, when it goes back to the last choice.
    readonly property string connectText: view.store.quickLast ? i18n("Connect to %1", view.store.lastLabel) : i18n("Connect")
    // The round button says "Connect to <place>" only when that fits its label (hero.labelFits); else "Connect".
    readonly property string heroConnectText: hero.labelFits ? connectText : i18n("Connect")
    // 0 Home, 1 Locations, 2 Providers, 3 Settings; the last three are sheets over Home.
    property int page: 0
    // The clock of "connected for mm:ss": a second hand while connected and shown; no command runs.
    property double clock: Date.now()
    // Shown: visible, in a window that is shown and not minimised. The kit's endless animations and
    // the clock run only then; the window reads everything again each time it is shown again (a
    // NordVPN sign-in done in its own app shows up). The popup reads when it opens (main.qml).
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
        enabled: view.appMode && view.page !== 0 && !confirmForget.visible && !confirmRemove.visible
        onActivated: view.page = 0
    }
    Timer {
        interval: 1000
        repeat: true
        running: view.live && view.connected && view.store.viewOpen
        onTriggered: view.clock = Date.now()
    }

    function img(name) { return Qt.resolvedUrl("../images/" + name + ".svg"); }
    function place(name) { return name.replace(/_/g, " "); }
    // Surfshark's list locations are "Country – City"; anything else is a profile added by hand.
    function isListLocation(name) { return name.indexOf(" – ") >= 0; }
    function countryOf(name) { return isListLocation(name) ? name.slice(0, name.indexOf(" – ")) : name; }
    function cityOf(name) { return isListLocation(name) ? name.slice(name.indexOf(" – ") + 3) : ""; }
    // "Country, City" for a list location, else the name as it is.
    function placeLabel(name) { return isListLocation(name) ? countryOf(name) + ", " + cityOf(name) : place(name); }
    // The chosen location, before connecting.
    function chosenPlace() {
        if (chosen === "surfshark") return store.location || store.profiles[0] || "";
        return store.location;
    }
    // Where the connection goes (connected or connecting) or would go (off).
    function targetPlace() {
        if (connected || connecting) return st.server ? placeLabel(st.server) : place(st.country || "");
        if (store.quickLast) return placeLabel(store.lastLabel);
        const where = chosenPlace();
        if (where !== "") return placeLabel(where);
        return chosen === "nordvpn" ? i18n("Fastest") : i18n("No location yet");
    }
    function targetCountry() { return place(st.country || "") || countryOf(st.server || ""); }
    function protocol() {
        if (st.protocol) return st.protocol;
        return (st.provider || chosen) === "surfshark" ? "WireGuard" : store.providerName(st.provider || chosen);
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
        if (connected) return i18n("Connected · %1", targetPlace());
        if (connecting) return i18n("Connecting…");
        return i18n("Not connected");
    }
    // Why Connect cannot be pressed, or what stands in the way; "" when nothing does.
    function hint() {
        if (store.statusError !== "") return i18n("The VPN service is not available right now, so the connection cannot be checked or changed.");
        if (store.vpnState !== "disconnected" || canConnect) return "";
        if (chosen === "nordvpn") {
            if (view.readiness === "Sign in needed") return i18n("Sign in to NordVPN in its app, then come back here.");
            if (readiness === "Not installed") return i18n("NordVPN is not installed on this computer. Add a Surfshark config in Providers to connect with Surfshark instead.");
            return "";
        }
        if (view.readiness === "Add a config") return i18n("Add a WireGuard config from your Surfshark account to connect from here.");
        if (readiness === "App only") return i18n("Connect with the Surfshark app, or add a WireGuard config to connect from here.");
        return i18n("No Surfshark locations yet. Add a config in Providers.");
    }
    // The marked row of Locations: while connected or connecting on the provider shown, the live
    // server (Surfshark: the profile; NordVPN: the country); else the place chosen here, none by default.
    function isMarked(name) {
        if ((connected || connecting) && st.provider === chosen)
            return chosen === "surfshark" ? name === st.server : name !== "" && place(name) === place(st.country || "");
        return store.location !== "" && name === store.location;
    }
    function toggleConnection() {
        if (store.vpnState === "disconnected") store.quickConnect();
        else store.disconnect();
    }
    function readinessKind(state) { return state === "Ready" ? "ok" : state === "" ? "unknown" : "attn"; }
    function useProvider(which) { view.store.provider = which; view.store.location = ""; }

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
    component Sheet: Item {
        id: sheet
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
            MouseArea { anchors.fill: parent; onClicked: view.page = 0 }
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
                onClicked: view.page = 0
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
                    status: view.connected ? "ok" : view.connecting ? "connecting"
                        : view.store.blocked || view.store.statusError !== "" ? "attn" : "off"
                    pulse: view.connecting
                    live: view.live
                }
                // The state, then where it goes, then (connected) the tunnel and how long.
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
                            : view.connected || view.connecting ? view.targetPlace()
                            : i18n("Selected: %1", view.targetPlace())
                        color: view.tokens.textSecondary
                    }
                    Line {
                        Layout.fillWidth: true
                        visible: view.connected
                        text: view.protocol() + " · " + view.elapsed()
                        color: view.tokens.textTertiary
                        font.pixelSize: view.tokens.typeCaption
                    }
                }
                PillButton {
                    primary: view.store.vpnState === "disconnected"
                    text: view.store.vpnState === "disconnected" ? i18n("Connect") : i18n("Disconnect")
                    Accessible.name: view.connected ? i18n("Disconnect") : view.connectText
                    enabled: !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                    onClicked: view.toggleConnection()
                }
            }
            Note {
                Layout.fillWidth: true
                visible: text !== ""
                text: view.store.blocked ? i18n("The kill switch is blocking the internet until the VPN connects.") : view.hint()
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

        // --- Rail: the app's icon, then Home, Locations and Settings; Refresh at the bottom ----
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
                            { page: 1, title: i18n("Locations"), icon: "globe" },
                            { page: 3, title: i18n("Settings"), icon: "configure" }]
                    delegate: RailButton {
                        required property var modelData
                        width: rail.width
                        text: modelData.title
                        icon.name: modelData.icon
                        selected: view.page === modelData.page || (view.page === 2 && modelData.page === 3)
                        onClicked: view.page = modelData.page
                    }
                }
            }
            // Reads everything again: status, providers (a NordVPN sign-in done in its app) and places.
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
            readonly property real gap: view.tokens.tileGap

            Kit.HeroCard {
                id: heroCard
                live: view.live
                x: home.gutter
                y: home.gutter
                width: home.width - 2 * home.gutter
                height: view.tokens.heroHeight
                tokens: view.tokens
                mode: view.connected ? "connected" : view.connecting ? "connecting" : "off"
                overline: view.connected ? i18n("Connected") : view.connecting ? i18n("Connecting") : i18n("Off")
                headline: view.caption()
                subline: view.connected ? i18n("Traffic goes through %1", view.targetCountry())
                    : view.connecting ? view.targetPlace()
                    : view.store.statusError !== "" ? "" : i18n("Selected: %1", view.targetPlace())
                detail: view.connected ? i18n("%1 · connected for %2", view.protocol(), view.elapsed())
                    : view.connecting ? ""
                    : view.store.blocked ? i18n("The kill switch is blocking the internet until the VPN connects.")
                    : view.hint()
                // While connecting: the two steps, the first done once the service says it is connecting.
                Column {
                    visible: view.connecting
                    spacing: view.tokens.space2
                    Repeater {
                        model: [i18n("Finding the server"), i18n("Starting the tunnel")]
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

            // Tiles: 3 columns, 2 rows: "loc loc key / rec kill nord".
            Item {
                id: tiles
                x: home.gutter
                y: heroCard.y + heroCard.height + home.gap
                width: home.width - 2 * home.gutter
                height: Math.max(220, actionBar.y - y - view.tokens.space2)
                readonly property real cell: (width - 2 * home.gap) / 3
                readonly property real row: (height - home.gap) / 2

                Kit.GlassTile {
                    x: 0; y: 0
                    width: 2 * tiles.cell + home.gap; height: tiles.row
                    tokens: view.tokens
                    interactive: true
                    title: i18n("Location")
                    emblem: view.img("emblem-location")
                    status: view.connected || view.connecting ? view.store.providerName(view.st.provider) + (view.st.ip ? " · " + view.st.ip : "")
                        : view.store.quickLast ? i18n("Your last choice · %1", view.store.providerName(view.store.connectProvider))
                        : view.chosen === "nordvpn" && view.store.location === "" ? i18n("Server picked automatically")
                        : view.store.providerName(view.chosen)
                    onClicked: view.page = 1
                    Line {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 60
                        text: view.targetPlace()
                        font.pixelSize: view.tokens.typeTileValue
                        font.weight: view.tokens.weightBold
                    }
                }
                Kit.GlassTile {
                    x: 2 * (tiles.cell + home.gap); y: 0
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    interactive: true
                    title: i18n("Surfshark key")
                    emblem: view.img("emblem-key")
                    status: view.store.profiles.length > 0 ? i18n("Imported") : i18n("Not added")
                    statusKind: view.store.profiles.length > 0 ? "ok" : "attn"
                    statusLarge: true
                    onClicked: view.page = 2
                }
                Kit.GlassTile {
                    x: 0; y: tiles.row + home.gap
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    title: i18n("Reconnect to my last country")
                    emblem: view.img("emblem-refresh")
                    status: view.st.last_label ? i18n("Last: %1", view.place(view.countryOf(view.st.last_label))) : i18n("Nothing yet")
                    statusRightMargin: view.tokens.switchWidth + view.tokens.space3
                    Kit.NovrinSwitch {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        tokens: view.tokens
                        Accessible.name: i18n("Reconnect to my last country")
                        checked: view.st.reconnect_last === "on"
                        enabled: !view.busy
                        onToggled: {
                            const want = checked;
                            checked = Qt.binding(() => view.st.reconnect_last === "on");
                            view.store.setReconnectLast(want);
                        }
                    }
                }
                Kit.GlassTile {
                    x: tiles.cell + home.gap; y: tiles.row + home.gap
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
                    x: 2 * (tiles.cell + home.gap); y: tiles.row + home.gap
                    width: tiles.cell; height: tiles.row
                    tokens: view.tokens
                    interactive: true
                    title: "NordVPN"
                    emblem: view.img("emblem-external-link")
                    status: view.store.providers.nordvpn === "Sign in needed" ? i18n("Sign in needed") : i18n("Uses its own app")
                    statusKind: view.store.providers.nordvpn === "Sign in needed" ? "attn" : ""
                    onClicked: view.store.openApp("nordvpn")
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
                Kit.RoundAction {
                    id: hero
                    live: view.live
                    anchors.centerIn: parent
                    tokens: view.tokens
                    mode: view.connected ? "connected" : view.connecting ? "connecting" : "idle"
                    progress: view.connected ? 1 : view.connecting ? (view.st.state === "connecting" ? 0.62 : 0.3) : 0
                    text: view.store.vpnState === "disconnected" ? view.heroConnectText : i18n("Disconnect")
                    // Whether connectText wraps within two lines at the label's width and font.
                    readonly property bool labelFits: fitProbe.lineCount <= 2 && fitProbe.contentWidth <= fitProbe.width
                    enabled: !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                    onClicked: view.toggleConnection()
                    // The label's twin, unseen and unlimited, to measure connectText.
                    Text {
                        id: fitProbe
                        visible: false
                        width: view.tokens.roundLabelWidth
                        wrapMode: Text.WordWrap
                        text: view.connectText
                        font.family: view.tokens.fontFamily
                        font.pixelSize: view.tokens.typeRoundLabel
                        font.weight: view.tokens.weightBold
                    }
                }
            }
        }

        // --- Locations ----------------------------------------------------------------------
        Sheet {
            id: locationsSheet
            title: i18n("Locations")
            open: view.page === 1
            readonly property var shown: {
                const q = search.text.toLowerCase();
                const names = view.chosen === "nordvpn" ? view.store.countries : view.store.profiles;
                const hits = names.filter(c => view.place(c).toLowerCase().includes(q));
                return view.chosen === "nordvpn" && q === "" ? [""].concat(hits) : hits;  // Fastest: no search
            }
            RowLayout {
                id: locationsHead
                width: parent.width
                spacing: view.tokens.space2
                Kirigami.SearchField {
                    id: search
                    Layout.fillWidth: true
                    placeholderText: view.chosen === "surfshark" ? i18n("Search locations") : i18n("Search countries")
                }
                PillButton {
                    text: "NordVPN"
                    primary: view.chosen === "nordvpn"
                    enabled: !view.busy
                    onClicked: view.useProvider("nordvpn")
                }
                PillButton {
                    text: "Surfshark"
                    primary: view.chosen === "surfshark"
                    enabled: !view.busy
                    onClicked: view.useProvider("surfshark")
                }
            }
            Note {
                y: locationsHead.height + view.tokens.space4
                width: parent.width
                visible: locationsSheet.shown.length === 0
                text: search.text !== "" ? i18n("Nothing matches “%1”.", search.text)
                    : i18n("No Surfshark locations yet. Add a config in Providers.")
            }
            ListView {
                y: locationsHead.height + view.tokens.space3
                width: parent.width
                height: parent.height - y
                clip: true
                spacing: 2
                model: locationsSheet.shown
                delegate: Rectangle {
                    id: row
                    required property string modelData
                    required property int index
                    readonly property bool current: view.isMarked(modelData)
                    width: ListView.view.width
                    height: 44
                    radius: view.tokens.radiusRow
                    color: current ? view.tokens.chipFill : rowHover.hovered ? view.tokens.glassBottom : view.tokens.transparent
                    activeFocusOnTab: true
                    Accessible.role: Accessible.ListItem
                    Accessible.name: rowName.text
                    Accessible.selected: row.current
                    Accessible.onPressAction: view.store.location = row.modelData
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            event.accepted = true;
                            view.store.location = row.modelData;
                        }
                    }
                    onActiveFocusChanged: if (activeFocus) ListView.view.positionViewAtIndex(index, ListView.Contain)
                    HoverHandler { id: rowHover }
                    TapHandler { onTapped: view.store.location = row.modelData }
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
                        Line {
                            id: rowName
                            Layout.maximumWidth: implicitWidth
                            Layout.fillWidth: true
                            text: row.modelData === "" ? i18n("Fastest") : view.place(view.countryOf(row.modelData))
                            font.weight: row.current ? view.tokens.weightBold : view.tokens.weightSemi
                        }
                        Line {
                            Layout.fillWidth: true
                            text: row.modelData === "" ? i18n("The quickest server for where you are")
                                : view.isListLocation(row.modelData) ? view.cityOf(row.modelData)
                                : view.chosen === "surfshark" ? i18n("Added by hand") : ""
                            color: view.tokens.textTertiary
                        }
                        PillButton {
                            visible: row.current && view.store.vpnState === "disconnected"
                            implicitHeight: 30
                            primary: true
                            text: i18n("Connect")
                            enabled: !view.busy && view.canConnect
                            onClicked: view.store.connect()
                        }
                        PillButton {
                            // Only profiles added by hand can be removed; list locations come from the saved key.
                            visible: view.chosen === "surfshark" && !view.isListLocation(row.modelData)
                            implicitHeight: 30
                            text: i18n("Remove…")
                            enabled: !view.busy
                            onClicked: {
                                confirmRemove.profile = row.modelData;
                                confirmRemove.open();
                            }
                        }
                    }
                }
            }
        }

        // --- Providers ----------------------------------------------------------------------
        Sheet {
            title: i18n("Providers")
            open: view.page === 2
            bodyHeight: providersColumn.implicitHeight
            Flickable {
                anchors.fill: parent
                contentHeight: providersColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: providersColumn
                    width: parent.width
                    spacing: view.tokens.space4
                    // NordVPN: signs in and installs through its own app.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.tokens.space2
                        Line {
                            Layout.fillWidth: true
                            text: "NordVPN"
                            font.pixelSize: view.tokens.typeBody
                            font.weight: view.tokens.weightBold
                        }
                        Kit.StatusDot { tokens: view.tokens; status: view.readinessKind(view.store.providers.nordvpn || "") }
                        Line {
                            text: view.store.providers.nordvpn || i18n("Checking…")
                            color: view.tokens.textSecondary
                        }
                    }
                    Note {
                        Layout.fillWidth: true
                        text: view.store.providers.nordvpn === "Sign in needed" ? i18n("Sign in to NordVPN in its app, then come back here.")
                            : view.store.providers.nordvpn === "Not installed" ? i18n("NordVPN is not installed on this computer.")
                            : view.store.providers.nordvpn === "Ready" ? i18n("Signed in. Pick the fastest server or a country in Locations.")
                            : i18n("NordVPN connects through its own app once you are signed in.")
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.tokens.space2
                        PillButton {
                            text: i18n("Open NordVPN")
                            onClicked: view.store.openApp("nordvpn")
                        }
                        Item { Layout.fillWidth: true }
                        PillButton {
                            primary: view.chosen === "nordvpn"
                            text: view.chosen === "nordvpn" ? i18n("In use") : i18n("Use NordVPN")
                            enabled: !view.busy && view.chosen !== "nordvpn"
                            opacity: primary || enabled ? 1 : 0.45  // In use is a state: not dimmed
                            onClicked: view.useProvider("nordvpn")
                        }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: view.tokens.hairline }
                    // Surfshark: WireGuard configs from the Surfshark account, or its own app.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.tokens.space2
                        Line {
                            Layout.fillWidth: true
                            text: "Surfshark"
                            font.pixelSize: view.tokens.typeBody
                            font.weight: view.tokens.weightBold
                        }
                        Kit.StatusDot { tokens: view.tokens; status: view.readinessKind(view.store.providers.surfshark || "") }
                        Line {
                            text: view.store.providers.surfshark || i18n("Checking…")
                            color: view.tokens.textSecondary
                        }
                    }
                    Note {
                        Layout.fillWidth: true
                        text: view.store.providers.surfshark === "App only" ? i18n("Connect with the Surfshark app, or add a WireGuard config to connect from here.")
                            : i18n("Add one config and every Surfshark location appears in Locations.")
                    }
                    Note {
                        Layout.fillWidth: true
                        textFormat: Text.StyledText
                        linkColor: view.tokens.overline
                        text: "<a href=\"https://my.surfshark.com/vpn/manual-setup/main\">"
                            + i18n("Get a config from your Surfshark account → Manual setup → WireGuard") + "</a>"
                        onLinkActivated: link => Qt.openUrlExternally(link)
                        HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    }
                    PillButton {
                        text: i18n("Add Surfshark config…")
                        enabled: !view.busy
                        onClicked: configPicker.open()
                    }
                    // As NordVPN's: its app at the left, In use (or Use) at the right.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.tokens.space2
                        PillButton {
                            text: i18n("Open Surfshark app")
                            onClicked: view.store.openApp("surfshark")
                        }
                        Item { Layout.fillWidth: true }
                        PillButton {
                            primary: view.chosen === "surfshark"
                            text: view.chosen === "surfshark" ? i18n("In use") : i18n("Use Surfshark")
                            enabled: !view.busy && view.chosen !== "surfshark"
                            opacity: primary || enabled ? 1 : 0.45  // In use is a state: not dimmed
                            onClicked: view.useProvider("surfshark")
                        }
                    }
                }
            }
        }

        // --- Settings -----------------------------------------------------------------------
        Sheet {
            title: i18n("Settings")
            open: view.page === 3
            bodyHeight: settingsColumn.implicitHeight
            Flickable {
                anchors.fill: parent
                contentHeight: settingsColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: settingsColumn
                    width: parent.width
                    // Only what can be changed here; novrin-vpn status reports no tunnel protocol, so none is shown.
                    SheetRow {
                        title: i18n("Auto-connect on open Wi-Fi")
                        subtitle: i18n("Connects when you join a Wi-Fi network without a password")
                        Kit.NovrinSwitch {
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
                    SheetRow {
                        title: i18n("Providers")
                        subtitle: i18n("NordVPN and Surfshark: sign-in, configs, the one in use")
                        PillButton {
                            text: i18n("Open")
                            onClicked: view.page = 2
                        }
                    }
                    SheetRow {
                        title: i18n("About")
                        subtitle: i18n("Novrin VPN connects through NordVPN or Surfshark")
                    }
                }
            }
        }
    }

    // Picks a downloaded Surfshark WireGuard config.
    QtDialogs.FileDialog {
        id: configPicker
        title: i18n("Add Surfshark config")
        nameFilters: [i18n("WireGuard configs (*.conf)")]
        onAccepted: view.store.importConfig(decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, "")))
    }

    // The only place a downloaded config is deleted: after a successful import, when the person agrees.
    Kirigami.PromptDialog {
        id: confirmForget
        property string file: ""
        title: i18n("Delete the downloaded file?")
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

    // The only place a Surfshark location is removed: after the person confirms it.
    Kirigami.PromptDialog {
        id: confirmRemove
        property string profile: ""
        title: i18n("Remove %1?", confirmRemove.profile)
        subtitle: i18n("To use this location again, you will need to add its config again.")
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
}
