// Novrin app kit: the design tokens of the approved Novrin look (design-tokens.md, 2026-12-14):
// colours, radii, spacing, type sizes and motion. The one file of the kit that holds colour
// literals; every other kit file reads them from here. One instance per view is enough: the kit's
// components make their own when none is passed in. Original Novrin work.
import QtQuick
import org.kde.kirigami as Kirigami

QtObject {
    id: tokens

    function rgba(r, g, b, a) { return Qt.rgba(r / 255, g / 255, b / 255, a); }
    // The colour halfway between two (a two-stop gradient as the kit's three stops).
    function blend(a, b) {
        const x = Qt.lighter(a, 1), y = Qt.lighter(b, 1);
        return Qt.rgba((x.r + y.r) / 2, (x.g + y.g) / 2, (x.b + y.b) / 2, (x.a + y.a) / 2);
    }

    // --- Colour styles (design-tokens.md §10) ------------------------------------------------
    // The accent family of the look, one of four, Novrin by default; persisted as the plasmoid's
    // colourStyle entry. Text, the status colours and the connected state (the ok teal) are the same
    // in every style. Alpha hex is #aarrggbb.
    property string style: "novrin"
    readonly property var styleNames: ["novrin", "violet", "emerald", "ember"]
    readonly property var styles: ({
        novrin: {
            backdrop: ["#131b4a", "#0e1330", "#0a0e25"], glowTopLeft: "#8c3554d1", glowBottomRight: "#4214b8a6",
            accent: ["#4a6cf0", "#3554d1", "#14a89a"], glow: "#bf3554d1", selectedFill: "#733554d1",
            emblem: ["#a8dcff", "#3554d1", "#0f8a86"],
            heroOff: ["#1b2358", "#10163a"], heroOffGlow: "#4d3554d1",
            heroConnecting: ["#3554d1", "#141c55"], heroConnectingGlow: "#6b7dd3fc"
        },
        violet: {
            backdrop: ["#26124a", "#180d33", "#100a26"], glowTopLeft: "#807c3aed", glowBottomRight: "#3ddb2777",
            accent: ["#9d6bff", "#7c3aed", "#c026d3"], glow: "#bf7c3aed", selectedFill: "#737c3aed",
            emblem: ["#e9d5ff", "#8b5cf6", "#4a1772"],
            heroOff: ["#2e1a5c", "#180f3a"], heroOffGlow: "#4d7c3aed",
            heroConnecting: ["#6d28d9", "#2a1060"], heroConnectingGlow: "#6bf0abfc"
        },
        emerald: {
            backdrop: ["#08302b", "#062420", "#041815"], glowTopLeft: "#47059669", glowBottomRight: "#420d9488",
            accent: ["#34d399", "#059669", "#0f766e"], glow: "#bf10b981", selectedFill: "#73059669",
            emblem: ["#a7f3d0", "#10b981", "#064e3b"],
            heroOff: ["#0f3d36", "#082420"], heroOffGlow: "#4d10b981",
            heroConnecting: ["#047857", "#06302a"], heroConnectingGlow: "#4d34d399"
        },
        ember: {
            backdrop: ["#3a1a10", "#26110b", "#1a0c08"], glowTopLeft: "#66ea580c", glowBottomRight: "#38f59e0b",
            accent: ["#fb923c", "#ea580c", "#d97706"], glow: "#bfea580c", selectedFill: "#73c2410c",
            emblem: ["#fed7aa", "#f97316", "#7c2d12"],
            heroOff: ["#45200f", "#26110b"], heroOffGlow: "#4dea580c",
            heroConnecting: ["#c2410c", "#4a1c0a"], heroConnectingGlow: "#4dfb923c"
        }
    })
    readonly property var current: styles[style] !== undefined ? styles[style] : styles.novrin

    // --- Colour: backdrop (window) -----------------------------------------------------------
    readonly property color backdropTop: current.backdrop[0]
    readonly property color backdropMid: current.backdrop[1]
    readonly property color backdropBottom: current.backdrop[2]
    readonly property color backdropBlue: current.glowTopLeft          // the glow at the top left
    readonly property color backdropTeal: current.glowBottomRight      // the glow at the bottom right
    readonly property color backdropViolet: Qt.alpha(current.accent[0], 0.20)
    readonly property color blobBlue: current.accent[1]
    readonly property color blobTeal: current.accent[2]

    // --- Colour: glass -----------------------------------------------------------------------
    readonly property color glassTop: rgba(255, 255, 255, 0.085)
    readonly property color glassBottom: rgba(255, 255, 255, 0.035)
    readonly property color glassBorder: rgba(255, 255, 255, 0.10)
    readonly property color glassBorderHover: rgba(255, 255, 255, 0.18)
    readonly property color chipFill: rgba(255, 255, 255, 0.10)
    readonly property color chipBorder: rgba(255, 255, 255, 0.16)

    // --- Colour: text ------------------------------------------------------------------------
    readonly property color textPrimary: "#eef2ff"
    readonly property color textSecondary: rgba(226, 232, 255, 0.76)
    readonly property color textTertiary: rgba(226, 232, 255, 0.60)
    readonly property color hairline: rgba(255, 255, 255, 0.10)
    readonly property color overline: "#93b4ff"
    readonly property color focusRing: "#7dd3fc"
    readonly property color white: "#ffffff"
    readonly property color textShadow: rgba(0, 0, 0, 0.30)

    // --- Colour: accent ----------------------------------------------------------------------
    readonly property var accentGradient: current.accent                          // 135deg, mid .5
    readonly property var switchOnGradient: [current.accent[1], current.accent[1], current.accent[2]]  // 135deg
    readonly property color selectedFill: current.selectedFill
    readonly property var emblemPalette: current.emblem                           // the hero's globe
    readonly property color switchOffTrack: rgba(255, 255, 255, 0.16)
    readonly property color switchKnob: "#ffffff"
    readonly property color switchKnobShadow: rgba(0, 0, 0, 0.30)
    readonly property color ringStart: current.accent[0]
    readonly property color ringEnd: "#2dd4bf"
    readonly property color ringTrack: rgba(255, 255, 255, 0.14)
    readonly property color ringGlow: rgba(45, 212, 191, 0.80)

    // --- Colour: category palettes [c1 highlight, c2 body, c3 shadow] ------------------------
    readonly property var paletteBrand: ["#a8dcff", "#3554d1", "#0f8a86"]
    readonly property var paletteTeal: ["#99f6e4", "#14b8a6", "#0b4f57"]
    readonly property var paletteBlue: ["#a5bdff", "#3554d1", "#16206b"]
    readonly property var paletteViolet: ["#c4b5fd", "#6d5bd6", "#271d6e"]
    readonly property var paletteSky: ["#a5e4ff", "#0ea5e9", "#0a3d6b"]
    readonly property var paletteAqua: ["#a5f3fc", "#0891b2", "#0b3a52"]
    readonly property var paletteIndigo: ["#b8c4ff", "#4f5fe0", "#1c1f6b"]

    // --- Colour: VPN hero, per state: radial glow, then the linear 150deg stops --------------
    // (off and connecting follow the style, 170deg; connected is the ok teal in every style)
    readonly property color heroOffGlow: current.heroOffGlow
    readonly property var heroOff: [current.heroOff[0], blend(current.heroOff[0], current.heroOff[1]), current.heroOff[1]]
    readonly property color heroConnectingGlow: current.heroConnectingGlow
    readonly property var heroConnecting: [current.heroConnecting[0], blend(current.heroConnecting[0], current.heroConnecting[1]), current.heroConnecting[1]]
    readonly property color heroConnectedGlow: rgba(94, 234, 212, 0.48)
    readonly property var heroConnected: ["#0f9488", "#0b5563", "#0b3045"]           // mid .55
    readonly property color heroShadow: rgba(0, 0, 0, 0.60)
    readonly property color heroConnectingShadow: Qt.alpha(current.accent[1], 0.60)
    readonly property color heroConnectedShadow: rgba(20, 184, 166, 0.55)
    readonly property color heroRing: rgba(255, 255, 255, 0.07)
    readonly property color heroStepFill: rgba(255, 255, 255, 0.12)
    readonly property color scrim: rgba(4, 7, 22, 0.62)                            // under a sheet

    // --- Colour: status ----------------------------------------------------------------------
    readonly property color statusOk: "#2dd4bf"
    readonly property color statusOkGlow: rgba(45, 212, 191, 0.70)
    readonly property color statusAttention: "#fbbf24"
    readonly property color statusAttentionGlow: rgba(251, 191, 36, 0.60)
    readonly property color statusAttentionBorder: rgba(251, 191, 36, 0.38)
    readonly property color statusAttentionTint: rgba(245, 158, 11, 0.30)
    readonly property color statusUnknown: "#94a3b8"
    readonly property color statusUnknownTint: rgba(148, 163, 184, 0.18)
    readonly property color statusConnecting: "#7dd3fc"
    readonly property color statusConnectingGlow: rgba(125, 211, 252, 0.60)
    readonly property real waitingOpacity: 0.55

    // --- Colour: round action button ---------------------------------------------------------
    readonly property var faceIdle: current.accent                                  // mid .45
    readonly property var faceRunning: ["#26306a", "#1e2658", "#151b45"]
    readonly property var faceConnected: ["#4fe3cf", "#14b8a6", "#0b6f78"]          // mid .45
    readonly property color faceIdleGlow: Qt.alpha(current.accent[1], 0.55)
    readonly property color faceRunningGlow: rgba(0, 0, 0, 0.35)
    readonly property color faceConnectedGlow: rgba(20, 184, 166, 0.50)
    readonly property color haloInner: current.glow                               // the Connect glow
    readonly property color haloOuter: Qt.alpha(current.accent[2], 0.25)
    readonly property color haloConnected: rgba(45, 212, 191, 0.70)
    readonly property color highlight: rgba(255, 255, 255, 0.50)
    readonly property color highlightRunning: rgba(255, 255, 255, 0.20)
    readonly property color insetTop: rgba(255, 255, 255, 0.40)
    readonly property color insetTopRunning: rgba(255, 255, 255, 0.20)
    readonly property color transparent: "transparent"

    // --- Radii -------------------------------------------------------------------------------
    readonly property int radiusWindow: 14
    readonly property int radiusSheet: 24
    readonly property int radiusCard: 24
    readonly property int radiusTile: 20
    readonly property int radiusHero: 28
    readonly property int radiusList: 16
    readonly property int radiusButton: 12
    readonly property int radiusRow: 10
    readonly property int radiusSwitch: 14

    // --- Spacing -----------------------------------------------------------------------------
    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 24
    readonly property int space6: 32
    readonly property int space7: 48
    readonly property int space8: 56
    readonly property int tileGap: 16
    readonly property int gutter: 24
    readonly property int tilePadding: 16
    readonly property int tapTarget: 40

    // --- Type (px) ---------------------------------------------------------------------------
    readonly property string fontFamily: Kirigami.Theme.defaultFont.family
    readonly property int typeHero: 48
    readonly property int typeHeroTitle: 34
    readonly property int typeHeadline: 22
    readonly property int typeTileTitle: 13
    readonly property int typeTileValue: 20
    readonly property int typeBody: 16
    readonly property int typeBodySmall: 15
    readonly property int typeRow: 14
    readonly property int typeCaption: 12
    readonly property int typeOverline: 12
    readonly property real overlineSpacing: 0.08 * typeOverline
    readonly property int typeButton: 14
    readonly property int typeRoundLabel: 15
    readonly property real typeRoundLabelLong: 12.5
    readonly property int roundLabelWidth: 72
    readonly property int weightBold: 700
    readonly property int weightHeavy: 750
    readonly property int weightSemi: 600

    // --- Sizes -------------------------------------------------------------------------------
    readonly property int roundDiameter: 104
    readonly property int roundFaceInset: 8
    readonly property real ringStroke: 3.5
    readonly property int switchWidth: 48
    readonly property int switchHeight: 28
    readonly property int switchKnobSize: 22
    readonly property int statusDot: 8
    readonly property int emblemMini: 40
    readonly property int emblemTile: 44
    readonly property int emblemGlobe: 216
    readonly property int heroHeight: 268
    readonly property int heroGrow: 24           // the hero's extra height while it is the focus
    readonly property int tileGapTight: 10       // the tiles' gap then

    // --- Motion (ms) -------------------------------------------------------------------------
    // Reduced motion (Plasma's animation speed at instant): every duration is 1 ms, nothing loops.
    readonly property bool reducedMotion: Kirigami.Units.longDuration === 0
    function ms(duration) { return reducedMotion ? 1 : duration; }
    readonly property int durationHover: ms(200)
    readonly property int durationPress: ms(250)
    readonly property int durationFade: ms(300)
    readonly property int durationRingStep: ms(450)
    readonly property int durationLabelPop: ms(450)
    readonly property int durationFace: ms(500)
    readonly property int durationSheet: ms(500)
    readonly property int durationLayout: ms(750)
    readonly property int durationHero: ms(900)
    readonly property int durationRingFirst: ms(1300)
    readonly property int durationRingSecond: ms(1200)
    readonly property int durationRipple: 2100
    readonly property int rippleStagger: 700
    readonly property int durationBreathe: 3600
    readonly property int durationFloat: 6000
    readonly property int durationDrift: 24000
    readonly property int durationTurn: 5000     // the globe's turn while connecting
    readonly property real springOvershoot: 1.2
    readonly property int easeDecelerate: Easing.OutCubic   // ease = cubic-bezier(.2,.8,.2,1)
    readonly property int easeSpring: Easing.OutBack        // spring = cubic-bezier(.32,1.22,.48,1)
}
