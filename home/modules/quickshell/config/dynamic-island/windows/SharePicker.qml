import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Wayland._WlrLayerShell
import QtQuick
import "../"
import "../base"

// Screen share source picker for xdg-desktop-portal-hyprland.
// xdph runs bridge `quickshell-share-picker` (hyprland/screen-share-picker.nix) and blocks until it exits.
// Bridge opens picker over IPC, then reads one reply line from its FIFO:
// `<flags>/screen:<name>`, `<flags>/window:<xdph handle>`, `<flags>/region` or empty for cancel.
// Flag `r` lets app reuse the choice (xdph restore token).
// Bridge itself runs slurp on `region`, after picker unmapped.
//
// Single tap selects, double tap or Enter shares.
// No share button: double click on a preview shares, as in GNOME and Windows pickers.
Scope {
    id: root

    readonly property int panelWidth: 760
    readonly property int columns: 3
    readonly property int visibleRows: 2
    readonly property int cellPadding: Spacing.spacing8
    readonly property int titleHeight: 24
    readonly property int contentWidth: panelWidth - 2 * Spacing.spacing12
    readonly property int cellWidth: Math.floor((contentWidth - Spacing.scrollGutter) / columns)
    readonly property int thumbWidth: cellWidth - 2 * cellPadding
    readonly property int thumbHeight: Math.round(thumbWidth * 9 / 16)
    readonly property int cellHeight: thumbHeight + titleHeight + 3 * cellPadding
    // Every tab gets height of two window rows, so switching tabs never resizes surface.
    readonly property int contentHeight: visibleRows * cellHeight

    readonly property var tabs: ["Bildschirme", "Fenster", "Bereich"]
    readonly property int screensTab: 0
    readonly property int windowsTab: 1
    readonly property int regionTab: 2

    property bool open: false
    property string fifo: ""
    property bool allowToken: false
    property int tab: screensTab
    property var windows: []
    property int windowIndex: 0
    property int screenIndex: 0

    // Left to right, then top to bottom, so arrow keys follow layout.
    readonly property var screens: Quickshell.screens.slice().sort((a, b) => a.x - b.x || a.y - b.y)

    function focusedScreen() {
        const mon = Hyprland.focusedMonitor;
        return mon ? Quickshell.screens.find(s => s.name === mon.name) ?? null : null;
    }

    // XDPH_WINDOW_SHARING_LIST: `<handle>[HC>]<class>[HT>]<title>[HE>]<address>[HA>]` per window.
    // Address is decimal, 0 without toplevel mapping.
    function parseWindowList(list) {
        const result = [];
        const pattern = /(\d+)\[HC>\]([\s\S]*?)\[HT>\]([\s\S]*?)\[HE>\](\d+)\[HA>\]/g;
        let m;
        while ((m = pattern.exec(list)) !== null) {
            const entry = DesktopEntries.heuristicLookup(m[2]);
            result.push({
                handle: m[1],
                title: m[3] || m[2],
                icon: Quickshell.iconPath(entry && entry.icon ? entry.icon : m[2], true),
                toplevel: toplevelAt(Number(m[4]))
            });
        }
        return result;
    }

    // Hyprland address as hex string, xdph sends it decimal.
    // Userspace addresses stay below 2^53, so Number compares exactly.
    function toplevelAt(address) {
        if (address === 0)
            return null;
        const t = Hyprland.toplevels.values.find(t => parseInt(t.address.replace(/^0x/, ""), 16) === address);
        return t ? t.wayland : null;
    }

    function show(fifo, windowList, allowToken) {
        if (open && root.fifo !== fifo)
            reply("");
        root.fifo = fifo;
        root.allowToken = allowToken;
        windows = parseWindowList(windowList);
        windowIndex = 0;
        const focused = focusedScreen();
        screenIndex = Math.max(0, screens.indexOf(focused));
        tab = screensTab;
        if (focused)
            pickerWindow.screen = focused;
        open = true;
    }

    // Answers bridge once per open.
    // Detached: a reload destroys running Process objects with this Scope.
    function reply(selection) {
        if (fifo === "")
            return;
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$1" > "$2"', "sh", selection, fifo]);
        fifo = "";
    }

    function share(source) {
        reply((allowToken ? "r" : "") + "/" + source);
        open = false;
    }

    function cancel() {
        reply("");
        open = false;
    }

    function commit() {
        if (tab === screensTab && screens[screenIndex])
            share("screen:" + screens[screenIndex].name);
        else if (tab === windowsTab && windows[windowIndex])
            share("window:" + windows[windowIndex].handle);
        else if (tab === regionTab)
            share("region");
    }

    function moveSelection(dx, dy) {
        if (tab === screensTab && screens.length > 0) {
            screenIndex = (screenIndex + dx + dy + screens.length) % screens.length;
        } else if (tab === windowsTab && windows.length > 0) {
            const next = windowIndex + dx + dy * columns;
            windowIndex = Math.max(0, Math.min(windows.length - 1, next));
            windowGrid.positionViewAtIndex(windowIndex, GridView.Contain);
        }
    }

    // Reload or shutdown mid-pick: bridge would wait for its timeout.
    Component.onDestruction: reply("")

    IpcHandler {
        target: "sharePicker"

        function open(fifo: string, windowList: string, allowToken: bool) {
            root.show(fifo, windowList, allowToken);
        }
    }

    PanelWindow {
        id: pickerWindow
        visible: (reveal.showing || !hideComplete) && !dismiss.superseded
        property bool hideComplete: true
        WlrLayershell.namespace: "quickshell-sharepicker"
        // No anchors: compositor centers card-sized surface.
        implicitWidth: card.width
        implicitHeight: card.height
        exclusiveZone: 0
        focusable: true
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        onVisibleChanged: {
            if (visible)
                keys.forceActiveFocus();
        }

        LauncherDismiss {
            id: dismiss
            hostWindow: pickerWindow
            watch: keys
            active: root.open
            onDismissed: root.cancel()
        }

        Item {
            id: keys
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                const k = event.key;
                if (k === Qt.Key_Escape)
                    root.cancel();
                else if (k === Qt.Key_Return || k === Qt.Key_Enter)
                    root.commit();
                else if (k === Qt.Key_Left || k === Qt.Key_Right)
                    root.moveSelection(k === Qt.Key_Right ? 1 : -1, 0);
                else if (k === Qt.Key_Up || k === Qt.Key_Down)
                    root.moveSelection(0, k === Qt.Key_Down ? 1 : -1);
                else if (k === Qt.Key_Tab || k === Qt.Key_Backtab)
                    root.tab = (root.tab + (k === Qt.Key_Tab ? 1 : -1) + root.tabs.length) % root.tabs.length;
                else
                    return;
                event.accepted = true;
            }

            // Same reveal as ModalOverlay.
            PopReveal {
                id: reveal
                anchors.fill: parent
                showing: root.open
                slideOffset: 0
                showDuration: 100
                hideDuration: 80
                enabled: showing
                onShowingChanged: {
                    if (showing)
                        pickerWindow.hideComplete = false;
                }
                onHidden: pickerWindow.hideComplete = true

                Card {
                    id: card
                    width: root.panelWidth + Shape.shadowOffset
                    height: body.implicitHeight + 2 * Spacing.spacing12 + Shape.shadowOffset

                    Column {
                        id: body
                        x: Spacing.spacing12
                        y: Spacing.spacing12
                        width: root.contentWidth
                        spacing: Spacing.spacing12

                        Row {
                            spacing: Spacing.spacing4

                            Repeater {
                                model: root.tabs

                                Item {
                                    id: tabButton
                                    required property int index
                                    required property string modelData
                                    width: tabLabel.implicitWidth + 2 * Spacing.spacing12
                                    height: 32
                                    scale: tabTap.pressed ? 0.96 : 1.0
                                    SquishBehavior on scale {}

                                    LauncherDelegateBg {
                                        active: root.tab === tabButton.index
                                        hovered: tabHover.hovered
                                        pressed: tabTap.pressed
                                    }

                                    Label {
                                        id: tabLabel
                                        anchors.centerIn: parent
                                        text: tabButton.modelData
                                    }

                                    HoverHandler {
                                        id: tabHover
                                        cursorShape: Qt.PointingHandCursor
                                    }

                                    TapHandler {
                                        id: tabTap
                                        onTapped: root.tab = tabButton.index
                                    }
                                }
                            }
                        }

                        Item {
                            width: parent.width
                            height: root.contentHeight

                            ScreenLayout {
                                anchors.fill: parent
                                visible: root.tab === root.screensTab
                            }

                            GridView {
                                id: windowGrid
                                visible: root.tab === root.windowsTab
                                width: parent.width - (scrollable ? Spacing.scrollGutter : 0)
                                height: parent.height
                                readonly property bool scrollable: contentHeight > height + 1
                                cellWidth: root.cellWidth
                                cellHeight: root.cellHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: root.windows

                                StepWheel {
                                    target: windowGrid
                                    rowStride: root.cellHeight
                                    rowsPerNotch: 1
                                }

                                delegate: SourceCell {
                                    required property var modelData
                                    required property int index
                                    width: root.cellWidth
                                    height: root.cellHeight
                                    source: modelData.toplevel
                                    title: modelData.title
                                    icon: modelData.icon
                                    selected: root.windowIndex === index
                                    onPicked: root.windowIndex = index
                                    onChosen: {
                                        root.windowIndex = index;
                                        root.commit();
                                    }
                                }
                            }

                            ScrollHandle {
                                target: windowGrid
                                visible: windowGrid.visible && windowGrid.scrollable
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                            }

                            Label {
                                anchors.centerIn: parent
                                visible: root.tab === root.windowsTab && root.windows.length === 0
                                text: "Keine Fenster zum Teilen offen"
                                font.weight: Font.Normal
                                color: Colors.textColorMuted
                            }

                            RegionCard {
                                anchors.centerIn: parent
                                visible: root.tab === root.regionTab
                            }
                        }

                        Item {
                            width: parent.width
                            height: tokenToggle.height

                            Row {
                                spacing: Spacing.spacing8

                                NetToggle {
                                    id: tokenToggle
                                    checked: root.allowToken
                                    onToggled: root.allowToken = !root.allowToken
                                }

                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Auswahl für diese App merken"
                                    font.weight: Font.Normal
                                }
                            }

                            Label {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.tab !== root.regionTab
                                text: "Doppelklick teilt die Auswahl"
                                font.pixelSize: Typography.fontSize12
                                font.weight: Font.Normal
                                color: Colors.textColorMuted
                            }
                        }
                    }
                }
            }
        }
    }

    // Screens placed as Hyprland arranges them, scaled into content area.
    component ScreenLayout: Item {
        id: layout

        readonly property real minX: Math.min(...root.screens.map(s => s.x))
        readonly property real minY: Math.min(...root.screens.map(s => s.y))
        readonly property real spanX: Math.max(...root.screens.map(s => s.x + s.width)) - minX
        readonly property real spanY: Math.max(...root.screens.map(s => s.y + s.height)) - minY
        // Title row under lowest screen stays outside scaled span.
        readonly property real scaleFactor: root.screens.length === 0 ? 1 : Math.min(width / spanX, (height - root.titleHeight - root.cellPadding) / spanY)
        readonly property real offsetX: (width - spanX * scaleFactor) / 2

        Repeater {
            model: root.screens

            SourceCell {
                required property var modelData
                required property int index
                x: layout.offsetX + (modelData.x - layout.minX) * layout.scaleFactor
                y: (modelData.y - layout.minY) * layout.scaleFactor
                width: modelData.width * layout.scaleFactor
                height: modelData.height * layout.scaleFactor + root.titleHeight + root.cellPadding
                thumbFill: true
                source: modelData
                title: modelData.name
                selected: root.screenIndex === index
                onPicked: root.screenIndex = index
                onChosen: {
                    root.screenIndex = index;
                    root.commit();
                }
            }
        }
    }

    // Preview of one source with its title below.
    component SourceCell: Item {
        id: cell

        property var source: null
        property string title: ""
        property string icon: ""
        property bool selected: false
        // Preview takes whole box above title, as screens keep their aspect in the layout.
        property bool thumbFill: false
        signal picked
        signal chosen

        scale: tap.pressed ? 0.97 : 1.0
        SquishBehavior on scale {}

        LauncherDelegateBg {
            anchors.margins: Spacing.spacing2
            active: cell.selected
            hovered: hover.hovered
            pressed: tap.pressed
        }

        Item {
            id: box
            x: root.cellPadding
            y: root.cellPadding
            width: cell.width - 2 * root.cellPadding
            height: cell.height - root.titleHeight - 3 * root.cellPadding + (cell.thumbFill ? root.cellPadding : 0)

            Rectangle {
                anchors.fill: preview.visible ? preview : parent
                radius: Shape.pillRadius
                color: Colors.progressBackground
                border.width: Shape.thinBorderWidth
                border.color: Colors.pillBorder
            }

            ScreencopyView {
                id: preview
                captureSource: root.open ? cell.source : null
                live: false
                paintCursor: false
                visible: hasContent
                readonly property real aspect: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 16 / 9
                width: cell.thumbFill ? box.width : Math.min(box.width, box.height * aspect)
                height: cell.thumbFill ? box.height : width / aspect
                anchors.centerIn: parent
            }

            TintedIcon {
                anchors.centerIn: parent
                visible: !preview.hasContent
                source: "../icons/icons8-desktop.svg"
                size: Typography.fontSize24
                color: Colors.textColorMuted
            }
        }

        Row {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.cellPadding
            height: root.titleHeight
            spacing: Spacing.spacing8

            Image {
                id: appIcon
                visible: cell.icon !== "" && status === Image.Ready
                width: Typography.fontSize16
                height: width
                anchors.verticalCenter: parent.verticalCenter
                source: cell.icon
                sourceSize: Qt.size(width, width)
            }

            Label {
                width: parent.width - (appIcon.visible ? appIcon.width + parent.spacing : 0)
                anchors.verticalCenter: parent.verticalCenter
                text: cell.title
                elide: Text.ElideRight
                horizontalAlignment: cell.thumbFill ? Text.AlignHCenter : Text.AlignLeft
            }
        }

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }

        TapHandler {
            id: tap
            onTapped: cell.picked()
            onDoubleTapped: cell.chosen()
        }
    }

    // Region gets drawn after picker closes, so one tap starts it.
    component RegionCard: Item {
        id: regionCard
        width: regionText.implicitWidth + 2 * Spacing.spacing24
        height: regionText.implicitHeight + 2 * Spacing.spacing24
        scale: regionTap.pressed ? 0.97 : 1.0
        SquishBehavior on scale {}

        LauncherDelegateBg {
            hovered: regionHover.hovered
            pressed: regionTap.pressed
            border.width: Shape.thinBorderWidth
        }

        Column {
            id: regionText
            anchors.centerIn: parent
            spacing: Spacing.spacing4

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Bereich auswählen"
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Zieh danach einen Rahmen auf dem Bildschirm auf."
                font.pixelSize: Typography.fontSize12
                font.weight: Font.Normal
                color: Colors.textColorMuted
            }
        }

        HoverHandler {
            id: regionHover
            cursorShape: Qt.PointingHandCursor
        }

        TapHandler {
            id: regionTap
            onTapped: root.share("region")
        }
    }
}
