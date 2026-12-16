// Novrin app kit: the VPN hero's globe, drawn rather than loaded, in a palette [c1 highlight,
// c2 body, c3 shadow]: a lit sphere with meridians and parallels, a tilted orbit with a server dot
// passing behind and in front of it, and a glossy highlight at the top left. phase turns the
// meridians (the globe turning; the hero animates it while connecting). Shapes and rectangles
// only, so it renders in software too. Original Novrin work.
import QtQuick
import QtQuick.Shapes

Item {
    id: globe

    property Tokens tokens: Tokens {}
    property var palette: tokens.emblemPalette
    property real phase: 0           // radians

    readonly property real d: Math.min(width, height) * 0.7     // the sphere; the orbit reaches past it
    readonly property real r: d / 2
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property color line: Qt.alpha(tokens.white, 0.30)

    // An ellipse's half, centred on the globe: rx by ry, the lower (or right) half or the other.
    component HalfEllipse: Shape {
        id: half
        property real rx
        property real ry
        property real dy: 0
        property bool vertical: false     // a meridian (top to bottom) rather than a parallel
        property bool other: false        // the left (or upper) half
        property color stroke: globe.line
        property real strokeWidth: 1.25
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: globe.tokens.transparent
            strokeColor: half.stroke
            strokeWidth: half.strokeWidth
            capStyle: ShapePath.RoundCap
            startX: half.vertical ? globe.cx : globe.cx - half.rx
            startY: half.vertical ? globe.cy - half.ry : globe.cy + half.dy
            PathArc {
                x: half.vertical ? globe.cx : globe.cx + half.rx
                y: half.vertical ? globe.cy + half.ry : globe.cy + half.dy
                radiusX: Math.max(0.01, half.rx)
                radiusY: Math.max(0.01, half.ry)
                direction: half.vertical === half.other ? PathArc.Counterclockwise : PathArc.Clockwise
            }
        }
    }

    // The orbit, tilted: its far half first, under the sphere.
    Item {
        id: orbit
        anchors.fill: parent
        rotation: -18
        HalfEllipse { rx: globe.width * 0.48; ry: globe.width * 0.14; other: true; stroke: Qt.alpha(globe.palette[0], 0.35); strokeWidth: 2 }
    }

    // The sphere: lit from the top left, a soft light pooled there.
    Fill {
        x: globe.cx - globe.r
        y: globe.cy - globe.r
        width: globe.d
        height: globe.d
        radius: globe.r
        angle: 150
        mid: 0.5
        colors: globe.palette
        glow: Qt.alpha(globe.palette[0], 0.75)
        glowX: 0.34; glowY: 0.3; glowRadius: 0.6; glowFade: 1
    }

    // Meridians, six a half-turn apart, each the front half of its circle; they move with phase.
    Repeater {
        model: 6
        delegate: HalfEllipse {
            required property int index
            readonly property real lon: ((globe.phase + index * Math.PI / 6) % Math.PI) - Math.PI / 2
            vertical: true
            rx: globe.r * Math.abs(Math.sin(lon))
            ry: globe.r
            other: lon < 0
            opacity: 0.35 + 0.65 * Math.cos(lon)     // fainter towards the rim
        }
    }
    // The equator and two parallels, their near halves.
    HalfEllipse { rx: globe.r; ry: globe.r * 0.2 }
    HalfEllipse { rx: globe.r * 0.87; ry: globe.r * 0.17; dy: -globe.r * 0.5 }
    HalfEllipse { rx: globe.r * 0.87; ry: globe.r * 0.17; dy: globe.r * 0.5 }

    // The rim and the gloss: a bright arc of light at the top left, a softer one under it.
    Rectangle {
        x: globe.cx - globe.r
        y: globe.cy - globe.r
        width: globe.d
        height: globe.d
        radius: globe.r
        color: globe.tokens.transparent
        border.width: 1.5
        border.color: Qt.alpha(globe.tokens.white, 0.28)
    }
    Rectangle {
        x: globe.cx - globe.r * 0.66
        y: globe.cy - globe.r * 0.78
        width: globe.r * 0.72
        height: globe.r * 0.34
        radius: height / 2
        rotation: -32
        color: Qt.alpha(globe.tokens.white, 0.34)
    }
    Rectangle {
        x: globe.cx - globe.r * 0.74
        y: globe.cy - globe.r * 0.34
        width: globe.r * 0.16
        height: globe.r * 0.16
        radius: width / 2
        color: Qt.alpha(globe.tokens.white, 0.30)
    }

    // The orbit's near half, over the sphere, with the server on it.
    Item {
        anchors.fill: parent
        rotation: orbit.rotation
        HalfEllipse { rx: globe.width * 0.48; ry: globe.width * 0.14; stroke: Qt.alpha(globe.palette[0], 0.85); strokeWidth: 2 }
        Rectangle {
            readonly property real t: 0.3 * Math.PI       // where on the near half
            width: Math.max(8, globe.d * 0.07)
            height: width
            radius: width / 2
            x: globe.cx + globe.width * 0.48 * Math.cos(t) - width / 2
            y: globe.cy + globe.width * 0.14 * Math.sin(t) - height / 2
            color: globe.tokens.white
            border.width: 2
            border.color: Qt.alpha(globe.palette[0], 0.9)
        }
    }
}
