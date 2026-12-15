// The Novrin VPN design kit (contents/ui/kit) on one sheet, to compare with the approved mockups:
// the Connect page composed of the new components (hero off, tiles, round button), the hero
// connecting and connected, then each component's states. Dev only: rendered by
// tools/render/render-vpn.sh OUTDIR PREFIX kit; not packaged.
import QtQuick
import org.kde.plasma.plasmoid
import "../../linux/plasmoid/org.novrin.vpn/contents/ui/kit" as Kit

// A PlasmoidItem only because the grabber shows a fullRepresentation.
PlasmoidItem {
    fullRepresentation: sheetComponent

    Component {
        id: sheetComponent
        Item {
            id: sheet
            width: 1056
            height: 1520

            readonly property Kit.Tokens tokens: Kit.Tokens {}
            function img(name) { return Qt.resolvedUrl("../../linux/plasmoid/org.novrin.vpn/contents/images/" + name + ".svg"); }

            component Label: Text {
                color: sheet.tokens.textTertiary
                font.family: sheet.tokens.fontFamily
                font.pixelSize: sheet.tokens.typeCaption
            }

            Kit.NovrinBackdrop { anchors.fill: parent; tokens: sheet.tokens }

            Column {
                x: sheet.tokens.gutter
                y: sheet.tokens.gutter
                width: sheet.width - 2 * sheet.tokens.gutter
                spacing: sheet.tokens.tileGap

                Kit.HeroCard {
                    width: parent.width
                    height: sheet.tokens.heroHeight
                    tokens: sheet.tokens
                    mode: "off"
                    overline: "Off"
                    headline: "Not connected"
                    subline: "Selected: Germany, Berlin"
                }
                Item {
                    id: tiles
                    readonly property real cell: (width - 2 * spacing) / 3
                    readonly property real spacing: sheet.tokens.tileGap
                    width: parent.width
                    height: 2 * 110 + spacing
                    Kit.GlassTile {
                        x: 0; y: 0
                        width: 2 * tiles.cell + tiles.spacing; height: 110
                        tokens: sheet.tokens
                        title: "Location"
                        emblem: sheet.img("emblem-location")
                        status: "Server picked automatically"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Germany, Berlin"
                            color: sheet.tokens.textPrimary
                            font.family: sheet.tokens.fontFamily
                            font.pixelSize: 18
                            font.weight: sheet.tokens.weightBold
                        }
                    }
                    Kit.GlassTile {
                        x: 2 * (tiles.cell + tiles.spacing); y: 0
                        width: tiles.cell; height: 110
                        tokens: sheet.tokens
                        title: "Surfshark key"
                        emblem: sheet.img("emblem-key")
                        status: "Imported"; statusKind: "ok"; statusLarge: true
                    }
                    Kit.GlassTile {
                        x: 0; y: 110 + tiles.spacing
                        width: tiles.cell; height: 110
                        tokens: sheet.tokens
                        title: "Reconnect to my last country"
                        emblem: sheet.img("emblem-refresh")
                        status: "Last: Germany"
                        Kit.NovrinSwitch { tokens: sheet.tokens; anchors.right: parent.right; anchors.bottom: parent.bottom; checked: true }
                    }
                    Kit.GlassTile {
                        x: tiles.cell + tiles.spacing; y: 110 + tiles.spacing
                        width: tiles.cell; height: 110
                        tokens: sheet.tokens
                        title: "Kill switch"
                        emblem: sheet.img("emblem-kill-switch")
                        status: "Blocks the internet if the tunnel drops"
                        Kit.NovrinSwitch { tokens: sheet.tokens; anchors.right: parent.right; anchors.bottom: parent.bottom; checked: true }
                    }
                    Kit.GlassTile {
                        x: 2 * (tiles.cell + tiles.spacing); y: 110 + tiles.spacing
                        width: tiles.cell; height: 110
                        tokens: sheet.tokens
                        title: "NordVPN"
                        emblem: sheet.img("emblem-external-link")
                        status: "Uses its own app"
                    }
                }
                Item {
                    width: parent.width
                    height: 140
                    Kit.RoundAction { anchors.centerIn: parent; tokens: sheet.tokens; mode: "idle"; text: "Connect" }
                }
                Kit.HeroCard {
                    width: parent.width
                    height: sheet.tokens.heroHeight
                    tokens: sheet.tokens
                    mode: "connecting"
                    overline: "Connecting"
                    headline: "Connecting…"
                    subline: "Germany, Berlin"
                    Repeater {
                        model: ["Finding the server", "Starting the tunnel"]
                        delegate: Rectangle {
                            required property string modelData
                            width: 300; height: 32
                            radius: sheet.tokens.radiusRow
                            color: sheet.tokens.heroStepFill
                            Text {
                                x: 40; anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData
                                color: sheet.tokens.textPrimary
                                font.family: sheet.tokens.fontFamily
                                font.pixelSize: sheet.tokens.typeBodySmall
                            }
                        }
                    }
                }
                Kit.HeroCard {
                    width: parent.width
                    height: sheet.tokens.heroHeight
                    tokens: sheet.tokens
                    mode: "connected"
                    overline: "Connected"
                    headline: "Connected · Germany, Berlin"
                    subline: "Traffic goes through Germany"
                    detail: "WireGuard · connected for 00:03"
                }
                Row {
                    spacing: 24
                    Repeater {
                        model: [["idle", "Connect", 0], ["connecting", "Cancel", 0.62], ["connected", "Disconnect", 1],
                                ["idle", "Check again now", 0]]
                        delegate: Column {
                            required property var modelData
                            spacing: 4
                            Kit.RoundAction { tokens: sheet.tokens; mode: parent.modelData[0]; text: parent.modelData[1]; progress: parent.modelData[2] }
                            Label { text: "RoundAction " + parent.modelData[0] }
                        }
                    }
                    Column {
                        spacing: 12
                        Kit.GlassTile {
                            width: 260; height: 96
                            tokens: sheet.tokens
                            accent: true
                            title: "GlassTile accent"
                            emblem: sheet.img("emblem-power")
                            status: "Connected"; statusKind: "ok"
                        }
                        Row {
                            spacing: 14
                            Kit.NovrinSwitch { tokens: sheet.tokens; checked: false }
                            Kit.NovrinSwitch { tokens: sheet.tokens; checked: true }
                            Repeater {
                                model: ["ok", "attn", "unknown", "waiting", "connecting", "off"]
                                delegate: Kit.StatusDot { required property string modelData; anchors.verticalCenter: parent.verticalCenter; tokens: sheet.tokens; status: modelData }
                            }
                        }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["emblem-location", "emblem-key", "emblem-refresh", "emblem-kill-switch", "emblem-power", "emblem-external-link"]
                                delegate: Image { required property string modelData; width: 40; height: 40; sourceSize: Qt.size(80, 80); source: sheet.img(modelData) }
                            }
                        }
                    }
                }
            }
        }
    }
}
