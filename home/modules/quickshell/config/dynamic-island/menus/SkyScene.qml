import QtQuick
import QtQuick.Shapes
import "SkyScene.js" as Sky
import "SkyPaint.js" as Paint

// Painted weather sky. Self-contained: no theme tokens, since the sky
// looks the same in every shell theme. Hour drives sun, moon and every color;
// condition + temp come from the forecast. Animation runs only while `animating`.
//
// Qt 6 rasterizes a Canvas in software and re-uploads it per repaint. A painted layer
// takes hundreds of brush strokes, so it paints them once per size, as a map without color.
// shaders/paint.frag colors the map on the GPU: scrubbing the hours changes uniforms and
// repaints no Canvas. Every moving part sits in scene graph items: clouds, fog and sails
// move their map, stars, rain and snow share stamps, the bolt draws as a Shape.
Item {
    id: root

    clip: true   // clouds and light run past the edges

    property real hour: 13          // 0..24, drives sky + sun/moon position
    property string condition: "clear"   // clear|partly|cloudy|fog|rain|snow|thunder
    property real temp: 18
    property real sunrise: 6        // local sunrise/sunset hours; warp the arc onto them
    property real sunset: 20
    property real latitude: 0       // place + date -> seasonal noon sun height and hue
    property int dayOfYear: 81      // 1..365; sun height, hue and the colors of the land
    property real cloud: 0          // 0..1 cloud cover; drives cloud count
    property real wind: 0           // km/h; cloud drift, sail speed, rain/snow slant
    property real windDir: 0        // meteorological degrees the wind comes from
    property real precip: 0         // mm; rain/drizzle particle density
    property real snow: 0           // cm; snow particle density
    property real moonPhase: 0      // 0..1; 0/1 new moon, 0.5 full
    property bool animating: false  // gate: true only while the calendar menu is open

    // Lightning state, owned here, mutated by Sky. Not a binding source.
    property var _p: ({})

    // Derived scene values shared by every layer. A fresh object per input change,
    // so one change signal covers all inputs.
    readonly property var _scene: Sky.scene(height, { hour: root.hour, base: root.condition, sr: root.sunrise, ss: root.sunset, lat: root.latitude, doy: root.dayOfYear, cloud: root.cloud, wind: root.wind, windDir: root.windDir, precip: root.precip, snow: root.snow, moon: root.moonPhase })
    readonly property var _colors: _scene.colors
    readonly property var _bodies: _scene.bodies

    // Frame counter the twinkle, sway and flap phases read; one step per tick.
    property int _frame: 0
    property real _flash: 0
    property var _boltPts: []
    property var _boltBody: []
    property real _boltX: 0.5

    // One step of every particle. Delegates advance themselves on it.
    signal tick

    // Stroke map plus its colors. `strokes(ctx)` paints the map, once per size.
    component PaintLayer: Canvas {
        id: map

        property var strokes
        property point origin: Qt.point(0, 0)             // map's corner in the frame `strokes` paints in
        property var colors                               // [deep, mid, lit], from Sky.scene
        property vector4d glow: root._colors.shine        // light on layer, strength in w
        property vector2d glowAt: Qt.vector2d(root._bodies.lightX, 0)
        property vector2d glowReach: Qt.vector2d(2.6, 0)
        property real relief: 0.75

        renderStrategy: Canvas.Threaded
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            if (width <= 0 || height <= 0)
                return;
            ctx.save();
            ctx.translate(-origin.x, -origin.y);
            strokes(ctx);
            ctx.restore();
        }
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            readonly property vector4d deep: map.colors[0]
            readonly property vector4d mid: map.colors[1]
            readonly property vector4d lit: map.colors[2]
            readonly property vector4d glow: map.glow
            readonly property vector2d glowAt: map.glowAt
            readonly property vector2d glowReach: map.glowReach
            readonly property vector2d texel: Qt.vector2d(0.7 / map.width, 0.7 / map.height)
            readonly property real relief: map.relief
            fragmentShader: "../shaders/paint.frag.qsb"
        }
    }

    // Small white brush mark, painted once. Images of one url share one texture.
    component Stamp: Canvas {
        property var strokes
        property string url

        // Hidden behind sky layer. `visible: false` would paint nothing.
        z: -1
        renderStrategy: Canvas.Threaded
        onPaint: {
            strokes(getContext("2d"), width, height);
            // Canvas still empty inside onPaint. onPainted runs on the render thread,
            // where JS fails with "Maximum call stack size exceeded".
            Qt.callLater(() => url = toDataURL());
        }
    }
    Stamp { id: streak; width: 12; height: 96; strokes: Paint.streak }
    Stamp { id: flake; width: 24; height: 24; strokes: Paint.flake }
    Stamp { id: star; width: 72; height: 72; strokes: Paint.star }

    PaintLayer {
        readonly property bool struck: root._flash > 0 && root._scene.storming

        anchors.fill: parent
        strokes: ctx => Paint.sky(ctx, width, height)
        colors: root._colors.sky
        glow: struck ? Qt.vector4d(root._colors.flash.x, root._colors.flash.y, root._colors.flash.z, root._flash * 0.8) : root._colors.glow
        glowAt: struck ? Qt.vector2d(root._boltX, 0.3) : Qt.vector2d(root._bodies.lightX, root._bodies.lightY / (Paint.SKY_FOOT * height))
        glowReach: Qt.vector2d(width / (1.7 * height), Paint.SKY_FOOT / 1.7)
    }

    Item {
        anchors.fill: parent
        visible: root._scene.starAlpha > 0.03

        Repeater {
            model: 80

            Image {
                readonly property real fx: Math.random()
                readonly property real fy: Math.random()
                readonly property real tw: Math.random() * 6.28

                source: flake.url
                x: fx * root.width
                y: fy * root.height * 0.6
                width: 1.4 + Math.random() * 2.4
                height: width
                mipmap: true
                opacity: root._scene.starAlpha * (0.5 + 0.5 * Math.sin(root._frame * 0.05 + tw)) * 0.9
            }
        }

        Repeater {
            model: 7

            Image {
                required property int index
                readonly property real fx: (index + Math.random()) / 7
                readonly property real fy: 0.06 + Math.random() * 0.36
                readonly property real tw: Math.random() * 6.28

                source: star.url
                width: root.height * (0.07 + Math.random() * 0.06)
                height: width
                x: fx * root.width
                y: fy * root.height
                mipmap: true
                opacity: root._scene.starAlpha * (0.75 + 0.25 * Math.sin(root._frame * 0.06 + tw))
            }
        }
    }

    // Sun or moon: disc plus light around it. Disc radius in the map: 0.07 of scene height.
    component Orb: PaintLayer {
        required property var body   // { x, y, r, disc } from Sky.scene
        property var phase           // moon only

        visible: body.disc > 0.01
        width: 2 * Paint.ORB_REACH * root.height
        height: width
        x: body.x * root.width - width / 2
        y: body.y - height / 2
        scale: body.r / (0.07 * root.height)
        opacity: body.disc
        strokes: ctx => Paint.orb(ctx, width, 0.07 * root.height, phase)
        glow: Qt.vector4d(0, 0, 0, 0)
    }
    Orb { body: root._bodies.sun; colors: root._colors.sun }
    Orb {
        body: root._bodies.moon
        colors: root._colors.moon
        // Rounded: raw phase moves every minute and would repaint each time.
        phase: Math.round(root.moonPhase * 240) / 240
        onPhaseChanged: requestPaint()
    }

    // Each cloud holds its map as a texture and drifts by position.
    Repeater {
        model: 9

        PaintLayer {
            id: cloudItem

            required property int index
            readonly property real sizeF: 0.75 + Math.random() * 0.8
            readonly property real lane: 0.12 + Math.random() * 0.3
            readonly property real speed: (0.08 + Math.random() * 0.22) * sizeF
            // Golden-ratio steps spread any count of clouds.
            readonly property real fx: (0.36 + index * 0.618 + Math.random() * 0.12) % 1
            readonly property real s: sizeF * root.height / 200
            // Centre x. The binding holds until the first tick replaces it.
            property real cx: fx * root.width

            visible: index < root._scene.cloudCount
            x: cx - width / 2
            y: root.height * lane - 34 * s
            width: 130 * s
            height: 62 * s
            opacity: root._scene.cloudOpacity
            strokes: ctx => Paint.cloud(ctx, s, index)
            colors: root._colors.cloud
            glow: Qt.vector4d(0, 0, 0, 0)

            Connections {
                target: root
                function onTick() {
                    cloudItem.cx += cloudItem.speed * root._scene.driftMag * root._scene.driftDir;
                    if (cloudItem.cx > root.width + cloudItem.width / 2)
                        cloudItem.cx = -cloudItem.width / 2;
                    if (cloudItem.cx < -cloudItem.width / 2)
                        cloudItem.cx = root.width + cloudItem.width / 2;
                }
            }
        }
    }

    Repeater {
        model: 3

        Item {
            id: bird

            readonly property real fx: Math.random()
            readonly property real lane: 0.18 + Math.random() * 0.2
            readonly property real speed: 0.25 + Math.random() * 0.2
            readonly property real ph: Math.random() * 6.28
            readonly property real lift: Math.sin(root._frame * 0.12 + ph) * 28
            property real bx: fx * root.width

            visible: root._scene.birds
            x: bx
            y: root.height * lane

            Rectangle { x: -6; y: -0.9; width: 6.5; height: 1.8; radius: 0.9; antialiasing: true; color: "#8c1e2638"; transformOrigin: Item.Right; rotation: bird.lift }
            Rectangle { x: -0.5; y: -0.9; width: 6.5; height: 1.8; radius: 0.9; antialiasing: true; color: "#8c1e2638"; transformOrigin: Item.Left; rotation: -bird.lift }

            Connections {
                target: root
                enabled: bird.visible
                function onTick() {
                    bird.bx += bird.speed;
                    if (bird.bx > root.width + 20)
                        bird.bx = -20;
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root._scene.storming
        color: "#fffceb"
        opacity: Math.max(0, root._flash) * 0.2
    }

    // Behind the land: bolt strikes beyond the ridge.
    Shape {
        anchors.fill: parent
        visible: root._scene.storming && root._flash > 0
        preferredRendererType: Shape.CurveRenderer

        BoltGlow { pass: Sky.BOLT_GLOW[0] }
        BoltGlow { pass: Sky.BOLT_GLOW[1] }
        ShapePath {
            strokeColor: "transparent"
            fillColor: Qt.rgba(1, 0.99, 0.93, Math.min(1, Math.max(0, root._flash) * 1.6))
            PathPolyline { path: root._boltBody }
        }
    }

    // pass = [width, rgb, alpha] from Sky.BOLT_GLOW.
    component BoltGlow: ShapePath {
        required property var pass

        strokeWidth: pass[0]
        strokeColor: Qt.rgba(pass[1][0] / 255, pass[1][1] / 255, pass[1][2] / 255, Math.max(0, root._flash) * pass[2])
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin

        PathPolyline { path: root._boltPts }
    }

    // Strip of land. Cropped to what its strokes reach, keeps the texture small.
    component Land: PaintLayer {
        required property rect reach      // in shares of the scene
        required property var paint       // paint(ctx, scene width, scene height)

        x: Math.round(reach.x * root.width)
        y: Math.round(reach.y * root.height)
        width: Math.round(reach.width * root.width)
        height: Math.ceil(reach.height * root.height)
        origin: Qt.point(x, y)
        strokes: ctx => paint(ctx, root.width, root.height)
    }
    Land { reach: Qt.rect(0, 0.42, 1, 0.38); paint: Paint.ridge; colors: root._colors.ridge }
    Land { reach: Qt.rect(0, 0.62, 1, 0.24); paint: Paint.plain; colors: root._colors.plain }
    Land { reach: Qt.rect(0, 0.76, 1, 0.24); paint: Paint.field; colors: root._colors.field }
    Land { reach: Qt.rect(0.2, 0.42, 0.34, 0.52); paint: Paint.poplars; colors: root._colors.trees }

    PaintLayer {
        id: tower
        height: root.height * 0.46
        width: height * 0.7
        x: Paint.MILL_X * root.width - width / 2
        y: Paint.MILL_FOOT * root.height - height
        strokes: ctx => Paint.mill(ctx, width, height)
        colors: root._colors.mill
    }
    // Lamp in the mill's window, dusk to dawn.
    Item {
        x: Paint.MILL_X * root.width
        y: Paint.LAMP_Y * root.height
        opacity: 1 - root._scene.dl
        visible: opacity > 0.03

        Repeater {
            model: 4
            Rectangle {
                required property int index
                readonly property real r: root.height * [0.085, 0.055, 0.032, 0.013][index]
                x: -r; y: -r; width: 2 * r; height: 2 * r
                radius: index === 3 ? r * 0.4 : r
                antialiasing: true
                color: index === 3 ? "#ffe9a8" : "#ffc45e"
                opacity: index === 3 ? 1 : 0.12
            }
        }
    }
    PaintLayer {
        id: sails
        width: 2 * Paint.SAIL * root.height
        height: width
        x: Paint.MILL_X * root.width - width / 2
        y: Paint.HUB_Y * root.height - height / 2
        rotation: 24
        strokes: ctx => Paint.sails(ctx, width)
        colors: root._colors.mill

        Connections {
            target: root
            function onTick() { sails.rotation = (sails.rotation + root._scene.sailTurn) % 360; }
        }
    }

    Item {
        anchors.fill: parent
        visible: root._scene.raining

        Repeater {
            model: 170

            Image {
                id: drop

                required property int index
                readonly property real fx: Math.random()
                readonly property real fy: Math.random()
                readonly property real len: 12 + Math.random() * 14
                readonly property real speed: 6 + Math.random() * 3.5
                property real dx: fx * root.width
                property real dy: fy * root.height

                source: streak.url
                visible: index < root._scene.rainCount
                x: dx
                y: dy
                width: 2.2 + (len - 12) / 9
                height: len
                mipmap: true
                antialiasing: true
                rotation: Math.atan2(root._scene.slant * 1.7, len) * 180 / Math.PI
                opacity: (0.35 + (len - 12) / 14 * 0.4) * (0.6 + 0.4 * root._scene.dl)

                Connections {
                    target: root
                    enabled: drop.visible
                    function onTick() {
                        drop.dy += drop.speed;
                        drop.dx += root._scene.slant;
                        if (drop.dy > root.height * 0.96) {
                            drop.dy = -10;
                            drop.dx = Math.random() * root.width;
                        }
                        if (drop.dx > root.width)
                            drop.dx -= root.width;
                        if (drop.dx < 0)
                            drop.dx += root.width;
                    }
                }
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: root._scene.snowing

        Repeater {
            model: 95

            Image {
                id: snowflake

                required property int index
                readonly property real ss: Math.random()
                readonly property real fx: Math.random()
                readonly property real fy: Math.random()
                readonly property real r: 1.6 + ss * 3
                readonly property real speed: 0.5 + ss * 1.1
                readonly property real d: Math.random() * 6.28
                property real dx: fx * root.width
                property real dy: fy * root.height

                source: flake.url
                visible: index < root._scene.snowCount
                x: dx - r
                y: dy - r
                width: 2 * r
                height: 2 * r
                rotation: d * 57
                mipmap: true
                opacity: 0.6 + Math.random() * 0.4

                Connections {
                    target: root
                    enabled: snowflake.visible
                    function onTick() {
                        snowflake.dy += snowflake.speed;
                        snowflake.dx += Math.sin(root._frame * 0.02 + snowflake.d) * 0.7 + root._scene.gust;
                        if (snowflake.dy > root.height * 0.97) {
                            snowflake.dy = -6;
                            snowflake.dx = Math.random() * root.width;
                        }
                        if (snowflake.dx > root.width)
                            snowflake.dx -= root.width;
                        if (snowflake.dx < 0)
                            snowflake.dx += root.width;
                    }
                }
            }
        }
    }

    // Fog bands, swaying by position. 18px wider than the scene on each side,
    // so the sway never bares an edge.
    Repeater {
        model: 4

        PaintLayer {
            required property int index

            visible: root._scene.fogging
            x: -18 + Math.sin(root._frame * 0.012 + index * 1.5) * 18
            y: root.height * (0.42 + index * 0.13)
            width: root.width + 36
            height: root.height * 0.25
            opacity: 0.85 - index * 0.1
            strokes: ctx => Paint.fog(ctx, width, height, index)
            colors: root._colors.fog
        }
    }

    // Edge darkening over everything, for text in the corners.
    Canvas {
        anchors.fill: parent
        renderStrategy: Canvas.Threaded
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: Sky.paintVignette(getContext("2d"), width, height)
    }

    // 15fps while open: every frame redraws the Bar surface at screen width,
    // and the compositor composites it again. Idle (menu closed) -> stopped.
    Timer {
        interval: 66
        repeat: true
        running: root.animating
        onTriggered: {
            root._frame++;
            root.tick();
            if (root._scene.storming) {
                if (Sky.stepStorm(root._p, root.width, root.height)) {
                    root._boltPts = root._p.boltPts;
                    root._boltBody = root._p.boltBody;
                    root._boltX = root._p.boltX;
                }
                root._flash = root._p.flash;
            }
        }
    }
}
