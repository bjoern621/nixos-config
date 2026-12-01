{
  inputs,
  config,
  pkgs,
  ...
}:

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

  # https://wiki.hypr.land/Nix/Hyprland-on-Home-Manager/#nixos-uwsm
  xdg.configFile."uwsm/env".source =
    "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh";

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

    # https://wiki.hypr.land/Useful-Utilities/Systemd-start/#uwsm
    systemd.enable = false;
  };
}
