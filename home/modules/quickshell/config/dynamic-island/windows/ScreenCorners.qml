import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Wayland._WlrLayerShell
import QtQuick
import "../"

Scope {
    // Toplevel lastIpcObject holds fullscreen state only as of last j/clients read.
    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name === "fullscreen")
                Hyprland.refreshToplevels();
        }
    }

    Component.onCompleted: Hyprland.refreshToplevels()

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: root
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "quickshell-noblur"
            WlrLayershell.layer: WlrLayer.Overlay

            anchors {
                top: true
                left: true
                right: true
                bottom: true
            }

            exclusiveZone: 0
            color: "transparent"
            mask: Region {}

            property int cornerRadius: 20

            readonly property HyprlandWorkspace workspace: Hyprland.monitorFor(modelData)?.activeWorkspace ?? null
            readonly property bool holdsUserFullscreen: workspace !== null && workspace.toplevels.values.some(isUserFullscreen)

            // SUPER + F fullscreen: internal mode 2, client told nothing (0).
            // App-requested fullscreen (video, game) reports client 2 and stays unframed.
            function isUserFullscreen(toplevel) {
                const ipc = toplevel.lastIpcObject;
                return ipc?.fullscreen === 2 && ipc?.fullscreenClient === 0;
            }

            // Hyprland draws no border on internal fullscreen, so the shell frames the screen.
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                radius: root.cornerRadius
                border.width: Shape.thinBorderWidth
                border.color: Qt.alpha(Colors.accentColor, 0.6)
                opacity: root.holdsUserFullscreen ? 1 : 0
                visible: opacity > 0
                SquishBehavior on opacity {}
            }

            CornerMask {
                radius: root.cornerRadius
                corner: 0
                x: 0
                y: 0
            }

            CornerMask {
                radius: root.cornerRadius
                corner: 1
                x: root.width - width
                y: 0
            }

            CornerMask {
                radius: root.cornerRadius
                corner: 2
                x: 0
                y: root.height - height
            }

            CornerMask {
                radius: root.cornerRadius
                corner: 3
                x: root.width - width
                y: root.height - height
            }
        }
    }

    component CornerMask: Item {
        id: mask

        property int radius: 20 // 12px inner radius with 8px offset keeps inner and outer arcs concentric, so outer radius is 20px
        // 0 = top-left, 1 = top-right, 2 = bottom-left, 3 = bottom-right
        property int corner: 0

        width: radius
        height: radius

        Canvas {
            id: maskCanvas
            anchors.fill: parent
            antialiasing: true

            // Fakes the rounded bezel of a physical display, so black is the
            // absence of screen rather than a themed surface. Not a Colors token.
            onPaint: {
                var context = getContext("2d");
                context.reset();

                context.fillStyle = "#000000";
                context.fillRect(0, 0, width, height);

                context.globalCompositeOperation = "destination-out";
                context.beginPath();

                if (mask.corner === 0) {
                    context.moveTo(width, height);
                    context.arc(width, height, width, Math.PI, 1.5 * Math.PI, false);
                } else if (mask.corner === 1) {
                    context.moveTo(0, height);
                    context.arc(0, height, width, 1.5 * Math.PI, 2 * Math.PI, false);
                } else if (mask.corner === 2) {
                    context.moveTo(width, 0);
                    context.arc(width, 0, width, 0.5 * Math.PI, Math.PI, false);
                } else {
                    context.moveTo(0, 0);
                    context.arc(0, 0, width, 0, 0.5 * Math.PI, false);
                }

                context.closePath();
                context.fill();
            }
        }

        // Canvas repaints itself on resize, which covers radius. corner has no
        // geometry to change, so it needs this.
        onCornerChanged: maskCanvas.requestPaint()
    }
}
