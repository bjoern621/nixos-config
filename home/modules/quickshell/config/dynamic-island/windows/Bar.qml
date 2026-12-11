import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import Quickshell.Wayland._WlrLayerShell
import QtQuick
import "../"

Variants {
    model: Quickshell.screens

    PanelWindow {
        id: root
        required property var modelData
        screen: modelData

        anchors {
            top: true
            left: true
            right: true
        }

        exclusiveZone: 0
        color: "transparent"

        // Bar is hover-only. It grabs the keyboard solely while the network menu's
        // password field is up, then releases it. Per-screen: only the Bar whose
        // menu is prompting claims focus.
        WlrLayershell.keyboardFocus: (networkView.passwordActive || bluetoothView.renameActive) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        property bool isHovered: false
        property bool pillHidden: true

        // MPRIS player lookup: prefer a playing player with real metadata, then
        // any playing, then paused. Mirrors NowPlayingModel.player.
        // A browser media session leaves artist empty (crams it into the title), so
        // a non-empty artist marks the richer desktop player.
        readonly property var mprisPlayer: {
            const players = Mpris.players.values;
            let playingRich = null, playingAny = null, paused = null;
            for (let i = 0; i < players.length; i++) {
                const p = players[i];
                if (p.playbackState === MprisPlaybackState.Playing) {
                    if (!playingAny)
                        playingAny = p;
                    if (!playingRich && p.trackArtist)
                        playingRich = p;
                } else if (!paused && p.playbackState === MprisPlaybackState.Paused) {
                    paused = p;
                }
            }
            return playingRich || playingAny || paused;
        }
        readonly property bool hasMprisPlayer: mprisPlayer !== null

        // Pill-only strip while out; grows to clear the tallest popup shown since the
        // pill came out. Battery iGPU is bandwidth-bound: each near-fullscreen layer
        // blend costs double-digit fps, so the surface tracks actual popup bottoms
        // rather than a fixed tall ceiling. A menu taller than the screen is clamped
        // by the compositor, not this value.
        // Never shrinks while the pill is out: Hyprland scales the stale buffer into
        // the shrunken box for one frame, squashing the pill to a sliver and exposing
        // the desktop behind, so a popup close must not resize the surface. The only
        // shrink is at pill hide, where the buffer is fully transparent and the
        // artifact invisible. Growth costs one mild dip frame, so it stays dynamic.
        implicitHeight: pillHidden ? 0 : Math.max(56, Math.ceil(popupSurfaceBottom) + Spacing.spacing8)

        // Bottom edge of the tallest shown or pending popup, in root coords.
        // Each popup is a direct child of interactionZone (anchored to root top, y=0).
        // Its bottom: popupItem.y plus reserved height (HoverMenu.reservedHeight), which covers sections the menu may open.
        // A pending popup (hover delay running) counts.
        // Surface grows before the menu maps.
        // Surface growth with a menu on screen shows a squashed or stretched buffer for a few frames.
        // statusGroup wraps its own HoverItems.
        // implicitHeight, since a wrapper's height follows its layout and can answer a pass late,
        // and the value below latches what it reads.
        // The bottom is computed before the visibility test:
        // a short-circuit registers no dependency on the size of a popup it skipped,
        // leaving a resize that happened while closed unseen.
        readonly property real popupBottom: {
            let maxB = 0;
            const scan = list => {
                for (const c of list) {
                    const p = c.popupItem;
                    if (!p)
                        continue;
                    const bottom = p.y + (p.reservedHeight ?? p.implicitHeight);
                    if ((p.visible || c.popupPending) && bottom > maxB)
                        maxB = bottom;
                }
            };
            scan(contentRow.children);
            scan(statusGroup.children);
            return maxB;
        }

        // popupBottom held at its high-water mark while the pill is out.
        // Reset only at pill hide (onPillHiddenChanged), so popup close and popup
        // content resize (calendar year nav) never shrink the surface.
        property real popupSurfaceBottom: 0
        onPopupBottomChanged: if (popupBottom > popupSurfaceBottom)
            popupSurfaceBottom = popupBottom;

        // Aggregate over popup-bearing children; each manages its own popup
        // (including any submenus nested inside that popup's outer Item).
        // statusGroup is a bare Row wrapper, so its HoverItems are scanned directly.
        readonly property bool anyPopupOpen: {
            for (const c of contentRow.children) if (c.popupOpen) return true;
            for (const c of statusGroup.children) if (c.popupOpen) return true;
            return false;
        }
        // A Region follows its item's geometry but not its visibility, so a closed popup
        // still punches its full rectangle into the input region, where it reads as a
        // backdrop swallowing clicks meant for the window underneath. Passing null instead
        // leaves that Region at its empty default. The test is the popup's visibility
        // rather than its popupOpen flag, so a rect lasts exactly as long as the popup is
        // on screen, including while it animates away.
        function maskItem(item) {
            return item && item.visible ? item : null;
        }

        // Input region = trigger strip / pill area + each visible popup's own region.
        // Each child's popupItem already absorbs its descendants (submenus, bridges) inside
        // its bounding box, so Bar references only direct children.
        mask: Region {
            Region { item: interactionZone }
            Region { item: root.maskItem(nowPlayingHoverItem.popupItem) }
            Region { item: root.maskItem(calendarHoverItem.popupItem) }
            // Sibling of calendar menu, outside its popupItem.
            Region { item: root.maskItem(dayPanel) }
            Region { item: root.maskItem(systemTray.popupItem) }
            Region { item: root.maskItem(networkHoverItem.popupItem) }
            Region { item: root.maskItem(bluetoothHoverItem.popupItem) }
            Region { item: root.maskItem(volumeHoverItem.popupItem) }
            Region { item: root.maskItem(batteryHoverItem.popupItem) }
        }

        // Launcher maps on one screen, so only that Bar slides out.
        // Without the name test every screen's surface grows.
        readonly property bool launcherOnThisScreen: Globals.launcherVisible && Globals.launcherScreenName === root.modelData.name

        readonly property bool shouldShowPill: zoneHover.hovered || anyPopupOpen || launcherOnThisScreen

        onShouldShowPillChanged: {
            if (shouldShowPill) {
                pillHideTimer.stop();
                pillHidden = false;
                if (!isHovered) {
                    isHovered = true;
                    slideOut.stop();
                    slideIn.start();
                }
            } else {
                pillHideTimer.restart();
            }
        }

        // The tray row expands for as long as the pill is on screen and no
        // longer, so the pill always slides back in at its resting width. The
        // collapse runs while the pill is off screen, where it costs nothing.
        // The surface shrink lands here too: buffer fully transparent, so the
        // stale-buffer squash cannot show.
        onPillHiddenChanged: if (pillHidden) {
            systemTray.expanded = false;
            popupSurfaceBottom = 0;
        }

        // interactionZone is the trigger strip + pill hit area. Open popups are NOT
        // included in its bounds. They're added to the input mask as separate
        // Region entries, so the hitbox matches the visible shape.
        Item {
            id: interactionZone
            width: pill.implicitWidth
            x: (root.width - width) / 2
            height: root.isHovered ? 44 : Spacing.spacing8
            anchors.top: parent.top

            HoverHandler {
                id: zoneHover
            }

            // A tray menu is dismissed by clicking off it. A click that misses
            // the bar's input region clears the tray's focus grab instead, so
            // this only has to cover the pill. The handler takes a passive grab
            // and never accepts the point, leaving the click to the component it
            // landed on: pressing the volume icon both mutes and dismisses.
            TapHandler {
                enabled: systemTray.popupOpen
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onTapped: function (eventPoint) {
                    const pos = eventPoint.scenePosition;
                    // The tray row toggles and swaps its own menu, so taps on it
                    // are left alone. The menu's top edge reaches a few pixels
                    // into interactionZone and needs excluding too.
                    const onTray = systemTray.contains(systemTray.mapFromItem(null, pos));
                    const onMenu = systemTray.popupItem.contains(systemTray.popupItem.mapFromItem(null, pos));
                    if (!onTray && !onMenu)
                        systemTray.closeMenu();
                }
            }

            // Hard offset shadow behind the pill.
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: Shape.shadowOffset
                y: pill.y + Shape.shadowOffset
                width: pill.implicitWidth
                height: pill.implicitHeight
                radius: pill.radius
                color: NeoTokens.ink
            }

            Rectangle {
                id: pill
                anchors.horizontalCenter: parent.horizontalCenter
                y: -implicitHeight - Spacing.spacing8

                implicitWidth: contentRow.implicitWidth + Spacing.spacing24
                implicitHeight: 32

                radius: Shape.pillRadius
                color: Colors.pillBackground

                border.width: Shape.thinBorderWidth
                border.color: Colors.pillBorder

                Row {
                    id: contentRow
                    anchors.centerIn: parent
                    spacing: Spacing.spacing8

                    // Gap after separator sits inside section as rightPadding.
                    // Row spacing would add it at once, outside animation.
                    Row {
                        spacing: 0
                        anchors.verticalCenter: parent.verticalCenter

                        // Duration of Hyprland workspace slide, pill resizes with switch.
                        ExpandSection {
                            horizontal: true
                            expanded: workspace3Apps.shown
                            duration: 479
                            anchors.verticalCenter: parent.verticalCenter

                            Row {
                                spacing: Spacing.spacing8
                                rightPadding: Spacing.spacing8

                                Workspace3Apps {
                                    id: workspace3Apps
                                    monitorName: root.modelData.name
                                }

                                Rectangle {
                                    width: 1
                                    height: Spacing.spacing16
                                    color: Colors.separatorColor
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }

                        WorkspaceIndicator {
                            monitorName: root.modelData.name
                        }
                    }

                    Rectangle {
                        visible: root.hasMprisPlayer
                        width: 1
                        height: Spacing.spacing16
                        color: Colors.separatorColor
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    HoverItem {
                        id: nowPlayingHoverItem
                        visible: root.hasMprisPlayer
                        pressedScale: 0.96
                        menu: nowPlayingMenu
                        onClicked: {
                            if (root.mprisPlayer)
                                root.mprisPlayer.togglePlaying();
                        }
                        // Smart shuffle and context disallows change with no MPRIS signal.
                        // Every open refetches them, from hover start to land before menu shows.
                        onPopupPendingChanged: {
                            if (popupPending)
                                NowPlayingModel.refreshPlaybackState();
                        }
                        NowPlaying {
                            id: nowPlaying
                            player: root.mprisPlayer
                            // Pill keeps visible: true while slid off-screen.
                            // Gate stops the visualiser animating an unseen surface.
                            barHidden: root.pillHidden
                        }
                    }

                    Rectangle {
                        width: 1
                        height: Spacing.spacing16
                        color: Colors.separatorColor
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    HoverItem {
                        id: calendarHoverItem
                        clickable: true
                        pressedScale: 0.96
                        menuOnClick: true
                        menu: calendarMenu
                        // Calendar open/close gates the weather fetch + scene animation,
                        // and the event read behind the day markers.
                        onPopupOpenChanged: {
                            WeatherService.setMenuOpen(popupOpen);
                            CalendarService.setMenuOpen(popupOpen);
                        }
                        DateTime {}
                    }

                    Rectangle {
                        width: 1
                        height: Spacing.spacing16
                        color: Colors.separatorColor
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    SystemTray {
                        id: systemTray
                        panelWindow: root
                        menuParent: interactionZone
                        menuTopY: pill.y + pill.implicitHeight + Spacing.spacing4
                    }

                    Rectangle {
                        width: 1
                        height: Spacing.spacing16
                        color: Colors.separatorColor
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    // WLAN, bluetooth, audio, battery form one tight group; no inner separators.
                    Row {
                        id: statusGroup
                        spacing: Spacing.spacing4
                        anchors.verticalCenter: parent.verticalCenter

                        HoverItem {
                            id: networkHoverItem
                            clickable: false
                            menu: networkMenu
                            // Menu open/close drives the singleton's scan loop + throughput.
                            onPopupOpenChanged: {
                                if (popupOpen)
                                    NetworkService.openMenu();
                                else
                                    NetworkService.closeMenu();
                            }
                            NetworkIcon {}
                        }

                        HoverItem {
                            id: bluetoothHoverItem
                            visible: BluetoothService.hasAdapter
                            clickable: false
                            menu: bluetoothMenu
                            // Menu open/close refcounts discovery in the singleton.
                            onPopupOpenChanged: {
                                if (popupOpen)
                                    BluetoothService.openMenu();
                                else
                                    BluetoothService.closeMenu();
                            }
                            BluetoothIcon {}
                        }

                        HoverItem {
                            id: volumeHoverItem
                            clickable: true
                            menu: volumeMenu
                            // Claim keyed by screen: a plain bool is last-writer-wins across Bars.
                            onPopupOpenChanged: {
                                Globals.setVolumeSliderOpen(root.modelData.name, popupOpen);
                                // Lists a Spotify device playing elsewhere beside the local outputs.
                                if (popupOpen)
                                    NowPlayingModel.refreshPlaybackState();
                            }
                            onClicked: {
                                if (Pipewire.defaultAudioSink?.audio)
                                    Pipewire.defaultAudioSink.audio.muted = !Pipewire.defaultAudioSink.audio.muted;
                            }
                            VolumeIcon {
                                id: volumeIcon
                            }
                        }

                        HoverItem {
                            id: batteryHoverItem
                            visible: HostFeatures.hasBattery
                            clickable: false
                            menu: batteryMenu
                            Battery {}
                        }
                    }
                }
            }

            Item {
                id: nowPlayingAnchor
                width: 0
                height: 0
                x: pill.x + (pill.implicitWidth - contentRow.implicitWidth) / 2 + nowPlayingHoverItem.x + nowPlayingHoverItem.width / 2
                y: pill.y + pill.implicitHeight
            }

            HoverMenu {
                id: nowPlayingMenu
                width: nowPlayingView.implicitWidth
                anchors.top: nowPlayingAnchor.top
                anchors.horizontalCenter: nowPlayingAnchor.horizontalCenter
                contentInteracting: nowPlayingView.sliderActive

                NowPlayingMenu {
                    id: nowPlayingView
                    width: implicitWidth
                    height: implicitHeight
                    player: root.mprisPlayer
                    aboutToShow: nowPlayingHoverItem.popupPending
                }
            }

            Item {
                id: volumeAnchor
                width: 0
                height: 0
                x: pill.x + (pill.implicitWidth - contentRow.implicitWidth) / 2 + statusGroup.x + volumeHoverItem.x + volumeHoverItem.width / 2
                y: pill.y + pill.implicitHeight
            }

            HoverMenu {
                id: volumeMenu
                width: volumeSlider.implicitWidth
                anchors.top: volumeAnchor.top
                anchors.horizontalCenter: volumeAnchor.horizontalCenter
                contentInteracting: volumeSlider.sliderActive
                onHidden: volumeSlider.outputExpanded = false

                VolumeSliderMenu {
                    id: volumeSlider
                    width: parent ? parent.width : 0
                    height: implicitHeight
                }
            }

            Item {
                id: networkAnchor
                width: 0
                height: 0
                x: pill.x + (pill.implicitWidth - contentRow.implicitWidth) / 2 + statusGroup.x + networkHoverItem.x + networkHoverItem.width / 2
                y: pill.y + pill.implicitHeight
            }

            HoverMenu {
                id: networkMenu
                width: networkView.implicitWidth
                anchors.top: networkAnchor.top
                anchors.horizontalCenter: networkAnchor.horizontalCenter
                contentInteracting: networkView.interactionActive
                onHidden: networkView.resetState()

                NetworkMenu {
                    id: networkView
                    width: parent ? parent.width : 0
                    height: implicitHeight
                    // Same budget as calendarView.
                    maxHeight: root.screen.height - 48
                }
            }

            Item {
                id: bluetoothAnchor
                width: 0
                height: 0
                x: pill.x + (pill.implicitWidth - contentRow.implicitWidth) / 2 + statusGroup.x + bluetoothHoverItem.x + bluetoothHoverItem.width / 2
                y: pill.y + pill.implicitHeight
            }

            HoverMenu {
                id: bluetoothMenu
                width: bluetoothView.implicitWidth
                anchors.top: bluetoothAnchor.top
                anchors.horizontalCenter: bluetoothAnchor.horizontalCenter
                contentInteracting: bluetoothView.interactionActive
                onHidden: bluetoothView.resetState()

                BluetoothMenu {
                    id: bluetoothView
                    width: parent ? parent.width : 0
                    height: implicitHeight
                }
            }

            Item {
                id: calendarAnchor
                width: 0
                height: 0
                x: pill.x + (pill.implicitWidth - contentRow.implicitWidth) / 2 + calendarHoverItem.x + calendarHoverItem.width / 2
                y: pill.y + pill.implicitHeight
            }

            HoverMenu {
                id: calendarMenu
                width: calendarView.implicitWidth
                anchors.top: calendarAnchor.top
                anchors.horizontalCenter: calendarAnchor.horizontalCenter
                // Pointer leaving the menu for the day panel would close both.
                contentInteracting: dayPanel.hovered

                CalendarMenu {
                    id: calendarView
                    width: implicitWidth
                    height: implicitHeight
                    popupOpen: calendarHoverItem.popupOpen
                    // Budget below pill: rest y 4 + pill 32 + menu gap 4 + 8 bottom margin.
                    // Constant, not calendarAnchor.y: pill.y animates and a live read
                    // would flip cell size mid-slide.
                    maxHeight: root.screen.height - 48
                }
            }

            // Day panel is a sibling, so calendarMenu's width and anchors stay untouched
            // and the grid holds its position whether the panel is up or not.
            DayEventsPanel {
                id: dayPanel

                dateKey: calendarView.selectedKey
                maxContentHeight: calendarView.gridHeight
                x: calendarMenu.x + calendarMenu.width + Spacing.spacing8
                // gapHeight read from the host, since HoverMenu insets its content by it.
                y: calendarMenu.y + calendarMenu.gapHeight + calendarView.gridCenterY - height / 2
                width: implicitWidth
                height: implicitHeight
            }

            Item {
                id: batteryAnchor
                width: 0
                height: 0
                x: pill.x + (pill.implicitWidth - contentRow.implicitWidth) / 2 + statusGroup.x + batteryHoverItem.x + batteryHoverItem.width / 2
                y: pill.y + pill.implicitHeight
            }

            HoverMenu {
                id: batteryMenu
                width: batteryView.implicitWidth
                anchors.top: batteryAnchor.top
                anchors.horizontalCenter: batteryAnchor.horizontalCenter

                BatteryMenu {
                    id: batteryView
                    width: implicitWidth
                    height: implicitHeight
                }
            }
        }

        Timer {
            id: pillHideTimer
            interval: 100
            onTriggered: {
                if (root.shouldShowPill)
                    return;
                root.isHovered = false;
                slideIn.stop();
                slideOut.start();
            }
        }

        NumberAnimation {
            id: slideIn
            target: pill
            property: "y"
            to: 4
            duration: 200
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            id: slideOut
            target: pill
            property: "y"
            to: -pill.implicitHeight - 8
            duration: 200
            easing.type: Easing.OutCubic
            onFinished: root.pillHidden = true
        }
    }
}
