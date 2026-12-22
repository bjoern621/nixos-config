# yazi as system file picker: app open/save dialogs through xdg-desktop-portal open yazi in kitty.
# Split: portal backend unit and .portal file come from NixOS xdg.portal, routing and picker config from Home Manager.
# Floating rule: rules.30-float-dialogs (home/modules/hyprland/windowrules.lua) matches class file-chooser.
# Portal lifecycle drop-in: home/modules/desktop-portals.nix.

{ pkgs, ... }:

{
  xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-termfilechooser ];

  home-manager.users.bjoern = {
    # Frontend reads routing only at start.
    # Running apps keep dialogs of old frontend until relog.
    xdg.configFile."xdg-desktop-portal/hyprland-portals.conf".text = ''
      [preferred]
      default=hyprland;gtk
      org.freedesktop.impl.portal.FileChooser=termfilechooser
    '';

    # yazi-wrapper.sh calls yazi with --chooser-file: opening a file picks it.
    # Save dialog: yazi starts on a placeholder with the suggested name; open it to save there.
    xdg.configFile."xdg-desktop-portal-termfilechooser/config".text = ''
      [filechooser]
      cmd=${pkgs.xdg-desktop-portal-termfilechooser}/share/xdg-desktop-portal-termfilechooser/yazi-wrapper.sh
      default_dir=$HOME
      env=TERMCMD=kitty --class file-chooser
      open_mode=suggested
      save_mode=suggested
    '';
  };
}
