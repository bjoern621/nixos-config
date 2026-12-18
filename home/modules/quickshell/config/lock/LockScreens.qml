import Quickshell
import Quickshell.Wayland
import "."

// Login panel on every screen, under a session lock.
// Session lock and greeter both show it.
// While unlocked, no WlSessionLockSurface exists.
// Compositor gets no surface to draw.
WlSessionLock {
	id: root

	required property AuthContext context

	WlSessionLockSurface {
		LockSurface {
			anchors.fill: parent
			context: root.context
		}
	}
}
