import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Wayland._WlrLayerShell
import "../"

// Keyboard focus, outside-click and focus-loss dismissal, shared by launcher overlays.
// Covers every close except Escape and picking an entry, which host owns.
//
// Two paths, neither redundant.
// Focus grab: surfaces are card-sized, click on another window never reaches overlay.
// Hyprland clears grab and swallows that click.
// Focus loss: keyboard focus leaving with no click, which grab does not report.
//
// Host must bind `WlrLayershell.keyboardFocus: <dismiss>.keyboardFocus`.
QtObject {
    id: root

    // Layer surface the grab covers.
    // Untyped: PanelWindow is not a declarable QML type here.
    required property var hostWindow
    // Focus holder inside hostWindow, watched for focus loss.
    required property Item watch
    // Tracks host visibility.
    property bool active: false

    // Another overlay opened after this one.
    // Host must unmap at once while superseded: `visible: <mapped> && !dismiss.superseded`.
    // Surface unmapping after its hide animation triggers Hyprland's unmap refocus,
    // which hands keyboard focus to window under pointer and closes newer overlay.
    // Unmapping before newer overlay maps lets that overlay take focus on map.
    readonly property bool superseded: Globals.activeLauncherOverlay !== null && Globals.activeLauncherOverlay !== root

    signal dismissed

    // Exclusive until overlay holds focus and grab, OnDemand after.
    // OnDemand on map loses focus two ways (Hyprland LayerSurface.cpp, InputManager.cpp):
    // - Pointer locked by a game: map skips keyboard focus.
    // - Window under pointer drops a surface on focus loss, such as Chrome's address bar suggestions:
    //   focus-follows-mouse returns focus to that window before grab starts.
    // Exclusive past that point pins focus through clicks on other windows: activeFocus never drops, neither path fires.
    readonly property int keyboardFocus: !active ? WlrKeyboardFocus.None : _grabbed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive

    // Latches once host holds keyboard focus, resets on close.
    property bool _focused: false
    // Set after _focused: grab request must reach compositor before OnDemand does.
    property bool _grabbed: false

    onActiveChanged: {
        if (active)
            Globals.activeLauncherOverlay = root;
        else
            _focused = _grabbed = false;
    }

    property Connections _focusLatch: Connections {
        target: root.watch
        function onActiveFocusChanged() {
            if (root.watch.activeFocus && root.active) {
                root._focused = true;
                root._grabbed = true;
            }
        }
    }

    onSupersededChanged: {
        if (superseded && active)
            dismissed();
    }

    property AutoCloseOnFocusLoss _focusLoss: AutoCloseOnFocusLoss {
        watch: root.watch
        armed: root.active
        onLost: {
            if (root._grab.active)
                root._lossCheck.restart();
            else
                root.dismissed();
        }
    }

    // Switch away from focused window to empty workspace clears keyboard focus past grab (Hyprland rawWindowFocus(nullptr)).
    // Overlay stays open across workspace switches, so that loss restarts grab.
    // New grab hands keyboard focus back to first grabbed surface.
    // Workspace event and wl_keyboard.leave arrive on separate sockets, in either order: check waits for both.
    property real _workspaceSwitchedAt: 0
    property Connections _workspaceSwitch: Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() {
            root._workspaceSwitchedAt = Date.now();
        }
    }

    property Timer _lossCheck: Timer {
        interval: 100
        onTriggered: {
            if (root.watch.activeFocus || !root.active)
                return;
            if (Date.now() - root._workspaceSwitchedAt < 500) {
                root._regrab = true;
                root._regrab = false;
            } else {
                root.dismissed();
            }
        }
    }

    // Drops grab for one binding pass.
    // Quickshell deletes grab without `cleared`, so no dismiss.
    property bool _regrab: false

    // Grab waits for focus on map.
    // Grab active before map sets seat focus directly, so Hyprland's focus state keeps previous window.
    // Any other layer unmapping (volume OSD, toast) then restores that window's focus past the grab.
    property HyprlandFocusGrab _grab: HyprlandFocusGrab {
        windows: [root.hostWindow]
        active: root.active && root._focused && !root._regrab
        onCleared: root.dismissed()
    }
}
