import QtQuick

// Swaps content when `contentKey` changes.
// Old copy slides out, new copy slides in from opposite side, both opaque.
// Matches Hyprland `workspaces` slide in hyprland/animations.lua: same duration, same bezier.
// Larger key enters from right, smaller from left, as Hyprland orders workspace IDs.
//
// Delegate must declare `property var value` and render from it.
//
// Usage:
//   SlideSwap {
//       contentKey: activeWorkspaceId
//       delegate: Label { property var value; text: value ?? "" }
//   }
Item {
    id: root

    property var contentKey
    property Component delegate
    // Hyprland speed 4.79 = 479ms.
    property int duration: 479

    clip: true
    implicitWidth: _current.contentWidth
    implicitHeight: _current.contentHeight

    component Slot: Item {
        id: slot
        property var value
        readonly property real contentWidth: loader.item ? loader.item.implicitWidth : 0
        readonly property real contentHeight: loader.item ? loader.item.implicitHeight : 0
        width: root.width
        height: root.height

        Loader {
            id: loader
            sourceComponent: root.delegate
            anchors.verticalCenter: parent.verticalCenter
        }
        Binding {
            target: loader.item
            property: "value"
            value: slot.value
            when: loader.item !== null
        }
    }

    Slot { id: slotA }
    Slot { id: slotB; visible: false }

    property Slot _current: slotA
    property Slot _incoming: slotB
    property bool _seeded: false

    ParallelAnimation {
        id: slideAnim
        NumberAnimation { id: outAnim; property: "x"; to: 0; duration: root.duration; easing.type: Easing.Bezier; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        NumberAnimation { id: inAnim; property: "x"; to: 0; duration: root.duration; easing.type: Easing.Bezier; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        onFinished: root._incoming.visible = false
    }

    onContentKeyChanged: {
        if (!_seeded) {
            _seeded = true;
            _current.value = contentKey;
            return;
        }
        if (contentKey === _current.value)
            return;

        // Interrupted slide jumps to its end, next one starts from rest.
        slideAnim.stop();
        _incoming.visible = false;
        _current.x = 0;

        const direction = contentKey > _current.value ? 1 : -1;
        const leaving = _current;
        const entering = _incoming;
        entering.value = contentKey;
        entering.x = direction * root.width;
        entering.visible = true;
        _current = entering;
        _incoming = leaving;

        outAnim.target = leaving;
        outAnim.to = -direction * root.width;
        inAnim.target = entering;
        slideAnim.start();
    }
}
