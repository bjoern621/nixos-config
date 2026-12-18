{ pkgs, ... }:

let
  volume-step = import ./volume-step.nix { inherit pkgs; };
in
{
  home.packages = [
    pkgs.playerctl
    volume-step
  ];

  wayland.windowManager.hyprland.extraLuaFiles."media-keys".content = ./media-keys.lua;
}
