// Novrin app kit: the VPN hero card of the Novrin look. A large gradient card per mode (off: navy,
// connecting: blue, connected: teal) cross-fading, a status chip (dot and overline word), a headline,
// a line and a detail line at the left, and the emblem (by default the globe) at the right inside
// faint rings, with a glow behind it. Off and connecting take the colour style; connected is the ok
// teal in every style. The emblem is the drawn globe (GlobeEmblem) unless an image is given. Only
// connecting loops: the globe turns, the glow pulses, the emblem floats and rings ripple out; under
// reduced motion or while not live nothing loops. Anything declared inside the card goes under the
// lines (the connect steps). Original Novrin work.
import QtQuick

Item {
    id: hero

    property Tokens tokens: Tokens {}
    property string mode: "off"      // off, connecting, connected
    property bool live: true         // false while the window is hidden or minimised: nothing loops
    property string overline         // the chip's word: OFF, CONNECTING, CONNECTED
    property string headline
    property string subline
    property string detail
    property url emblem              // an image instead of the drawn globe
    property real emblemSize: tokens.emblemGlobe
    default property alias content: extra.data

    readonly property real emblemX: width * 0.78

    implicitWidth: 1008
    implicitHeight: tokens.heroHeight
    clip: true

    component Face: Fill {
        property string forMode
        anchors.fill: parent
        radius: hero.tokens.radiusHero
        angle: 170
        glowX: 0.78; glowY: 0.5; glowRadius: 0.42; glowFade: 1
        opacity: hero.mode === forMode ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: hero.tokens.durationHero } }
    }
    Face { forMode: "off"; colors: hero.tokens.heroOff; glow: hero.tokens.heroOffGlow }
    Face { forMode: "connecting"; colors: hero.tokens.heroConnecting; glow: hero.tokens.heroConnectingGlow }
    Face { forMode: "connected"; colors: hero.tokens.heroConnected; mid: 0.55; glow: hero.tokens.heroConnectedGlow }

    // Faint still rings around the emblem.
    Repeater {
        model: 7
        delegate: Rectangle {
            required property int index
            x: hero.emblemX - width / 2
            y: hero.height / 2 - height / 2
            width: hero.emblemSize * 0.75 + index * 56
            height: width
            radius: width / 2
            color: hero.tokens.transparent
            border.width: 1
            border.color: hero.tokens.heroRing
            opacity: 1 - index * 0.1
        }
    }
    // Ripples while connecting: 2.1 s, three staggered .7 s, scale .95 > 1.9, opacity .9 > 0.
    Repeater {
        model: 3
        delegate: Rectangle {
            id: ripple
            required property int index
            x: hero.emblemX - width / 2
            y: hero.height / 2 - height / 2
            width: hero.emblemSize * 0.8
            height: width
            radius: width / 2
            color: hero.tokens.transparent
            border.width: 1.5
            border.color: Qt.alpha(hero.tokens.white, 0.35)
            opacity: 0
            visible: running.running
            SequentialAnimation {
                id: running
                running: hero.live && hero.mode === "connecting" && hero.visible && !hero.tokens.reducedMotion
                loops: Animation.Infinite
                PauseAnimation { duration: ripple.index * hero.tokens.rippleStagger }
                ParallelAnimation {
                    NumberAnimation { target: ripple; property: "scale"; from: 0.95; to: 1.9; duration: hero.tokens.durationRipple; easing.type: Easing.OutCubic }
                    NumberAnimation { target: ripple; property: "opacity"; from: 0.9; to: 0; duration: hero.tokens.durationRipple }
                }
                PauseAnimation { duration: (2 - ripple.index) * hero.tokens.rippleStagger }
            }
        }
    }
    // The breathing glow behind the emblem.
    Fill {
        x: hero.emblemX - width / 2
        y: hero.height / 2 - height / 2
        width: hero.emblemSize * 1.25
        height: width
        radius: width / 2
        glow: hero.mode === "connected" ? hero.tokens.heroConnectedGlow
            : hero.mode === "connecting" ? hero.tokens.heroConnectingGlow : hero.tokens.heroOffGlow
        glowRadius: 0.5
        scale: breath.scale
        opacity: breath.opacity
    }
    Image {
        x: hero.emblemX - width / 2
        y: hero.height / 2 - height / 2 + breath.drift
        width: hero.emblemSize
        height: width
        sourceSize: Qt.size(width * 2, height * 2)
        source: hero.emblem
        visible: hero.emblem.toString() !== ""
        smooth: true
    }
    GlobeEmblem {
        id: globe
        x: hero.emblemX - width / 2
        y: hero.height / 2 - height / 2 + breath.drift
        width: hero.emblemSize
        height: width
        visible: hero.emblem.toString() === ""
        tokens: hero.tokens
        palette: hero.mode === "connected" ? hero.tokens.paletteTeal : hero.tokens.emblemPalette
        opacity: hero.mode === "off" ? 0.82 : 1
        Behavior on opacity { NumberAnimation { duration: hero.tokens.durationHero } }
    }
    Rectangle {  // the border
        anchors.fill: parent
        radius: hero.tokens.radiusHero
        color: hero.tokens.transparent
        border.width: 1
        border.color: hero.tokens.glassBorder
    }

    Column {
        id: lines
        anchors.left: parent.left
        anchors.leftMargin: 40
        anchors.verticalCenter: parent.verticalCenter
        width: hero.emblemX - hero.emblemSize / 2 - 56 - anchors.leftMargin
        spacing: hero.tokens.space2

        Rectangle {  // the status chip
            width: chipRow.implicitWidth + 24
            height: 24
            radius: height / 2
            color: hero.tokens.chipFill
            visible: hero.overline.length > 0
            Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: 8
                StatusDot {
                    anchors.verticalCenter: parent.verticalCenter
                    tokens: hero.tokens
                    size: 7
                    status: hero.mode === "connected" ? "ok" : hero.mode === "connecting" ? "connecting" : "off"
                    pulse: hero.mode === "connecting"
                }
                Text {
                    text: hero.overline.toUpperCase()
                    color: hero.tokens.textPrimary
                    font.family: hero.tokens.fontFamily
                    font.pixelSize: hero.tokens.typeOverline
                    font.weight: hero.tokens.weightBold
                    font.letterSpacing: hero.tokens.overlineSpacing
                }
            }
        }
        Text {
            width: parent.width
            text: hero.headline
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            color: hero.tokens.textPrimary
            font.family: hero.tokens.fontFamily
            font.pixelSize: hero.tokens.typeHeroTitle
            font.weight: hero.tokens.weightBold
            font.letterSpacing: -0.02 * font.pixelSize
        }
        Text {
            width: parent.width
            text: hero.subline
            visible: text.length > 0
            wrapMode: Text.WordWrap
            color: hero.tokens.textPrimary
            opacity: 0.92
            font.family: hero.tokens.fontFamily
            font.pixelSize: hero.tokens.typeBody
        }
        Text {
            width: parent.width
            text: hero.detail
            visible: text.length > 0
            topPadding: hero.tokens.space1
            color: hero.tokens.textSecondary
            font.family: hero.tokens.fontFamily
            font.pixelSize: hero.tokens.typeTileTitle
        }
        Column {
            id: extra
            width: parent.width
            spacing: hero.tokens.space1
        }
    }

    // While connecting: the glow pulses (scale 1 > 1.06, opacity .85 > 1, 3.6 s), the emblem floats
    // (8 px, 6 s) and the globe turns (5 s a turn); each settles back when connecting ends.
    QtObject {
        id: breath
        property real scale: 1
        property real opacity: 1
        property real drift: 0
    }
    SequentialAnimation {
        running: hero.live && hero.visible && hero.mode === "connecting" && !hero.tokens.reducedMotion
        loops: Animation.Infinite
        onRunningChanged: if (!running) { breath.scale = 1; breath.opacity = 1; }
        ParallelAnimation {
            NumberAnimation { target: breath; property: "scale"; from: 1; to: 1.06; duration: hero.tokens.durationBreathe / 2; easing.type: Easing.InOutSine }
            NumberAnimation { target: breath; property: "opacity"; from: 0.85; to: 1; duration: hero.tokens.durationBreathe / 2; easing.type: Easing.InOutSine }
        }
        ParallelAnimation {
            NumberAnimation { target: breath; property: "scale"; from: 1.06; to: 1; duration: hero.tokens.durationBreathe / 2; easing.type: Easing.InOutSine }
            NumberAnimation { target: breath; property: "opacity"; from: 1; to: 0.85; duration: hero.tokens.durationBreathe / 2; easing.type: Easing.InOutSine }
        }
    }
    SequentialAnimation {
        running: hero.live && hero.visible && hero.mode === "connecting" && !hero.tokens.reducedMotion
        loops: Animation.Infinite
        onRunningChanged: if (!running) breath.drift = 0
        NumberAnimation { target: breath; property: "drift"; from: -4; to: 4; duration: hero.tokens.durationFloat / 2; easing.type: Easing.InOutSine }
        NumberAnimation { target: breath; property: "drift"; from: 4; to: -4; duration: hero.tokens.durationFloat / 2; easing.type: Easing.InOutSine }
    }
    NumberAnimation {
        target: globe
        property: "phase"
        from: 0
        to: 2 * Math.PI
        duration: hero.tokens.durationTurn
        running: hero.live && hero.visible && hero.mode === "connecting" && !hero.tokens.reducedMotion
        loops: Animation.Infinite
    }
}
