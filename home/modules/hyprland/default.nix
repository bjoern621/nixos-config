{
  inputs,
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:

let
  hyprland = config.wayland.windowManager.hyprland;

  # Same loop as Home Manager's own reload on hyprland.lua change.
  reloadHyprland = ''
    if [[ -d "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr" ]]; then
      for i in $(${hyprland.finalPackage}/bin/hyprctl instances -j | ${lib.getExe pkgs.jq} -r '.[].instance'); do
        ${hyprland.finalPackage}/bin/hyprctl -i "$i" reload config-only
      done
    fi
  '';

  # Mirrors Home Manager's luaFileName.
  # Mismatch fails build: target without source.
  luaFilePath = name: lib.replaceStrings [ "." ] [ "/" ] (lib.removeSuffix ".lua" name) + ".lua";
in
{
  imports = [
    ./hyprpaper.nix
    ./app-launcher.nix
    ./keybinds.nix
    ./launch-here.nix
    ./pin.nix
    ./animations.nix
    ./clipboard-history.nix
    ./emoji-picker.nix
    ./window-switcher.nix
    ./preferred-workspaces.nix
    ./hyprpolkit.nix
    ./monitors.nix
    ./no_update_notice.nix
    ./windowrules.nix
    ./mozza-mail.nix
    ./disable_middle_click_paste.nix
    ./media-keys.nix
    ./brightness-keys.nix
    ./autostart.nix
    ./mouse-cursor.nix
    ./settings/default.nix
    ./mouse-accel.nix
    ./screenshot.nix
    ./screen-share-picker.nix
    ./smart-gaps.nix
    ./floating-size.nix
    ./stepped-resize.nix
    ./window-tags.nix
    ./wallpaper-chooser.nix
    ./theme-switcher.nix
    ./hdr-toggle.nix
    ./edp-refresh-rate.nix
  ];

  # Auto-start Hyprland uwsm after login
  # https://www.youtube.com/watch?v=7QLhCgDMqgw
  # https://wiki.hypr.land/Useful-Utilities/Systemd-start/#in-tty
  # Already done by display manager.
  # programs.zsh = {
  #   enable = true;
  #   profileExtra = ''
  #     if [ -z "$WAYLAND_DISPLAY" ] && [ "$XDG_VTNR" = 1 ]; then
  #       exec uwsm start hyprland-uwsm.desktop
  #     fi
  #   '';
  # };

  xdg.configFile = {
    # https://wiki.hypr.land/Nix/Hyprland-on-Home-Manager/#nixos-uwsm
    "uwsm/env".source = "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh";
  }
  # Home Manager reloads Hyprland only on hyprland.lua change.
  # hyprland.lua holds require lines alone.
  # Edit to an extraLuaFiles file leaves it unchanged.
  // lib.mapAttrs' (
    name: _: lib.nameValuePair "hypr/${luaFilePath name}" { onChange = reloadHyprland; }
  ) hyprland.extraLuaFiles;

  # Hide uuctl (from uwsm, enabled in modules/hyprland.nix) from the app launcher
  xdg.desktopEntries."uuctl" = {
    name = "uuctl";
    exec = "uuctl";
    noDisplay = true;
    type = "Application";
  };

  wayland.windowManager.hyprland = {
    enable = true;

    # Lua config generator. Config lives in per-module .lua files wired via
    # extraLuaFiles; hyprland.lua only requires them, alphabetically by attr
    # name. Window rule order matters, hence the rules.NN- attr prefixes.
    configType = "lua";

    # Patched build comes from modules/hyprland.nix.
    # Own package lands first on PATH: start-hyprland then runs unpatched nixpkgs build.
    package = osConfig.programs.hyprland.package;
    portalPackage = osConfig.programs.hyprland.portalPackage;

    # https://wiki.hypr.land/Useful-Utilities/Systemd-start/#uwsm
    systemd.enable = false;
  };
}
