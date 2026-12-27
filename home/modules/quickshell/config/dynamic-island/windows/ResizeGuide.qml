import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland._WlrLayerShell
import QtQuick
import "../"
import "../animations"
import "../base"

// Strip at the default split position while the mouse resizes tiled windows.
// hyprland/stepped-resize.lua sends "resize-guide <monitor> [<axis>,<position>,<from>,<length>]...".
// Coordinates are monitor-local. No split in the event hides the strips.
Scope {
    id: root

    property string monitorName: ""
    // Axis name to { position, from, length }.
    property var splits: ({})

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name !== "custom" || !event.data.startsWith("resize-guide "))
                return;
            const [, monitorName, ...parts] = event.data.split(" ");
            const splits = {};
            for (const part of parts) {
                const [axis, position, from, length] = part.split(",");
                splits[axis] = { position: Number(position), from: Number(from), length: Number(length) };
            }
            root.monitorName = monitorName;
            root.splits = splits;
        }
    }

    Strip { axis: "x" }
    Strip { axis: "y" }

    component Strip: PanelWindow {
        id: strip

        required property string axis

        readonly property bool vertical: axis === "x"
        readonly property var split: root.splits[axis] ?? null
        // Last shown split, so the strip keeps its place while it fades out.
        property var shownSplit: ({ position: 0, from: 0, length: 0 })
        // As wide as the gap between two tiled windows.
        readonly property int thickness: Spacing.spacing4
        readonly property int offset: shownSplit.position - thickness / 2
        readonly property int start: shownSplit.from + Spacing.spacing12
        readonly property int length: Math.max(thickness, shownSplit.length - 2 * Spacing.spacing12)

        onSplitChanged: {
            if (!split) {
                reveal.hide();
                return;
            }
            shownSplit = split;
            screen = Quickshell.screens.find(s => s.name === root.monitorName) ?? screen;
            visible = true;
            reveal.show();
        }

        visible: false
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        // Clicks and the running resize pass through.
        mask: Region {}

        WlrLayershell.namespace: "quickshell-resize-guide"
        WlrLayershell.layer: WlrLayer.Top

        anchors {
            top: true
            left: true
        }
        margins {
            left: strip.vertical ? strip.offset : strip.start
            top: strip.vertical ? strip.start : strip.offset
        }
        implicitWidth: vertical ? thickness : length
        implicitHeight: vertical ? length : thickness

        PopReveal {
            id: reveal
            anchors.fill: parent
            slideOffset: 0
            transformOrigin: Item.Center
            onHidden: strip.visible = false

            Rectangle {
                anchors.fill: parent
                radius: strip.thickness / 2
                color: Colors.accentColor
                opacity: 0.6
            }
        }
    }
}
