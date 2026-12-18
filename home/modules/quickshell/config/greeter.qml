import QtQuick
import Quickshell
import Quickshell.Services.Greetd
import "lock" as Lock
import "dynamic-island" as Island

// Login screen.
// greetd starts it inside a Hyprland of its own (modules/display-manager.nix).
// Same panel as session lock, same volume and brightness OSDs as user session.
// Lock and island trees both define Colors, Spacing and Typography.
// Qualified imports keep them apart.
ShellRoot {
	id: root

	Lock.AuthContext {
		id: auth
		viaGreetd: true
		user: Quickshell.env("GREETER_USER") ?? ""

		// Session lock stays held through launch.
		// Hyprland exits on launched, before any unlocked frame.
		onSucceeded: Greetd.launch([Quickshell.env("GREETER_SESSION")], [], false)
	}

	// greetd starts session once greeter exits.
	// Exiting Hyprland ends greeter.
	Connections {
		target: Greetd

		function onLaunched(): void {
			Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.exit()"]);
		}
	}

	Lock.LockScreens {
		context: auth
		locked: true
	}

	Island.VolumeOsd {}
	Island.BrightnessOsd {}
}
