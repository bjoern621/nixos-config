import QtQuick
import Quickshell
import Quickshell.Wayland
import "."

// Login panel surface, rendered once per screen on session lock and greeter.
// Authentication goes through the shared AuthContext.
Rectangle {
	id: root

	required property AuthContext context

	color: Colors.background

	// Physical px per design unit, per output.
	// Hyprland runs eDP-1 at scale 2 (home/modules/hyprland/monitors.lua).
	// Panel sizes assume 1.6 physical px per unit there.
	// Unlisted outputs take the surface's own scale, leaving content unscaled.
	readonly property real designScale: {
		switch (Screen.name) {
		case "eDP-1":
			return 1.6;
		default:
			return Screen.devicePixelRatio;
		}
	}
	readonly property real uiScale: designScale / Screen.devicePixelRatio

	LoginPanel {
		id: panel
		anchors.fill: parent
		contentScale: root.uiScale

		userName: root.context.user || "Benutzer"
		loading: root.context.unlockInProgress
		loadingMessage: root.context.attemptKind === "face" ? "Gesicht wird erkannt…"
			: root.context.attemptKind === "passkey" ? "Sicherheitsschlüssel…"
			: "Wird überprüft…"
		failureMessage: root.context.failureMessage
		failureVisible: root.context.showFailure
		passwordText: root.context.currentText

		// Keep every monitor's field in sync via the shared buffer.
		onPasswordEdited: text => root.context.currentText = text
		onPasswordSubmitted: root.context.tryPassword()
		onFaceRequested: root.context.tryFace()
		onPasskeyRequested: root.context.tryPasskey()

		// forceActiveFocus is scoped to each surface's own window, so the compositor
		// still routes keys to the focused monitor; the shared buffer keeps every
		// field's text in sync.
		Component.onCompleted: focusPassword()
	}
}
