{ ... }:

{
  # Binds live in keybinds.lua, strip in quickshell (windows/ResizeGuide.qml).
  wayland.windowManager.hyprland.extraLuaFiles."stepped-resize".content = ./stepped-resize.lua;
}
