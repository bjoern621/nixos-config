-- CS2 runs under Xwayland, whose emulated pointer lock drops mid-game.
-- Freed cursor reaches other monitor, which follow_mouse then focuses.
-- Confinement holds only while cs2 has focus.
-- Keybinds still switch workspaces.
hl.window_rule({ name = "cs2-confine-pointer", match = { class = "cs2" }, confine_pointer = true })
