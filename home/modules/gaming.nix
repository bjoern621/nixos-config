{ pkgs, ... }:

# Note: Steam, gamemode and the kernel live in modules/gaming.nix.
{
  home.packages = with pkgs; [
    bottles
    heroic
    prismlauncher
  ];

  wayland.windowManager.hyprland.extraLuaFiles."rules.34-gaming".content = ./gaming.lua;
}
