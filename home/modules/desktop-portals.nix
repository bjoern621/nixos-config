# XDG Desktop Portals and toolkit integration for Hyprland.
#
# Hyprland provides its own portal (xdg-desktop-portal-hyprland) for
# screencopy and window management, but it does NOT implement:
#   - FileChooser  (native file picker dialogs)
#   - Settings     (color-scheme, font, cursor — see desktop-theme.nix)
#   - AppChooser, Email, etc.
#
# xdg-desktop-portal-gtk fills these gaps. It reads its values from dconf
# (set in desktop-theme.nix) and serves them over D-Bus to any app that
# queries the portal.
# FileChooser goes to xdg-desktop-portal-termfilechooser instead (modules/file-chooser.nix).
#
# Qt integration:
#   platformTheme "gtk3" makes Qt apps use:
#     - The portal file picker instead of Qt's built-in one
#     - GTK icon theme and font settings
#   This is set here for all Qt apps, and also in the Quickshell systemd
#   service (quickshell.nix) which needs it for icon resolution.
#
# GSETTINGS_SCHEMA_DIR workaround:
#   NixOS nests schema directories under per-package paths in the Nix store.
#   GLib's default schema lookup doesn't traverse these, so gsettings calls
#   (from the portal, from GTK apps opening file dialogs, etc.) fail silently.
#   We point GLib directly at the two required schema sets:
#     - gsettings-desktop-schemas: base desktop settings (color-scheme, fonts)
#     - gtk3: FileChooser dialog settings (sorting, path bar, etc.)

{ pkgs, ... }:

{
  home.packages = [ pkgs.xdg-desktop-portal-gtk ];

  qt = {
    enable = true;
    platformTheme.name = "gtk3";
  };

  home.sessionVariables.GSETTINGS_SCHEMA_DIR = builtins.concatStringsSep ":" [
    "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas"
    "${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}/glib-2.0/schemas"
  ];

  # Show dotfiles in file dialogs.
  # Portal picker is GTK3, reads org/gtk/settings; Nautilus is GTK4, reads org/gtk/gtk4/settings.
  # Toggling Ctrl+H in one never reaches other.
  dconf.settings = {
    "org/gtk/settings/file-chooser".show-hidden = true;
    "org/gtk/gtk4/settings/file-chooser".show-hidden = true;
  };

  # Portal stack lifecycle hardening. Two independent failures leave file
  # dialogs broken for apps that are already running:
  #
  #   1. Backend crash. xdg-desktop-portal-gtk exits with "Error reading events
  #      from display: broken pipe" when its Wayland connection drops (Hyprland
  #      restart, suspend/resume, monitor reconfiguration). The packaged unit
  #      ships Restart=no, so the FileChooser backend stays dead afterwards.
  #
  #   2. Frontend restart. xdg-desktop-portal is PartOf=graphical-session.target,
  #      so any cycle of that target stops and restarts the whole portal stack.
  #      Chromium/Electron apps (Chrome, VSCode, Spotify) cache their D-Bus proxy
  #      to org.freedesktop.portal.Desktop at startup and never reconnect, so a
  #      frontend restart silently kills their open/save/download dialogs until
  #      the app itself is restarted.
  #
  #   3. Environment race. The frontend resolves its backend config from
  #      $XDG_CURRENT_DESKTOP-portals.conf and honours the UseIn= key of each
  #      .portal file. UWSM sets XDG_CURRENT_DESKTOP in the systemd user manager
  #      from wayland-wm-env@.service, which runs Before=graphical-session-pre.
  #      The xdg-desktop-autostart drop-in below pulls the frontend up with
  #      Wants=, which carries no ordering, so systemd exec'd the frontend in
  #      parallel with the env preloader and it won the race by ~180ms. With
  #      XDG_CURRENT_DESKTOP unset it never loaded hyprland-portals.conf and
  #      discarded hyprland.portal (UseIn=wlroots;Hyprland;sway;Wayfire;river),
  #      leaving ScreenCast, Screenshot and GlobalShortcuts with no backend.
  #      Those interfaces were then never exported on D-Bus, which breaks screen
  #      sharing: the app shows its own source picker, then captures nothing.
  #      After=graphical-session-pre.target holds the frontend until the
  #      preloader has exited and the environment is populated.
  #
  # Clearing PartOf detaches the units from target-restart propagation. They
  # still start on D-Bus activation and still stop with the user manager at
  # logout. Restart=on-failure revives them after a genuine crash; with the
  # frontend now surviving target churn, backend restarts are transparent
  # because the frontend re-resolves the impl backend per request.
  #
  # StartLimitIntervalSec=0 disables systemd's start rate limiter. The default
  # (5 starts within 10s) defeats Restart=on-failure: a single Wayland
  # disconnect (Hyprland restart, suspend/resume, monitor reconfiguration) makes
  # xdg-desktop-portal-gtk crash and restart in a tight burst, the burst trips
  # the limiter, and systemd then refuses to start it again with
  # 'start-limit-hit'. The FileChooser backend stays dead until a manual restart
  # or relogin, which is why file dialogs silently stop opening mid-session.
  # With the limiter off, RestartSec=1 still throttles to one restart per second
  # and the backend recovers once Wayland is reachable again.
  #
  # Drop-ins are used instead of systemd.user.services because a full unit would
  # shadow the package's ExecStart/BusName.
  xdg.configFile =
    let
      lifecycle = ''
        [Unit]
        PartOf=
        StartLimitIntervalSec=0
        After=graphical-session-pre.target

        [Service]
        Restart=on-failure
        RestartSec=1
      '';
    in
    {
      "systemd/user/xdg-desktop-portal.service.d/lifecycle.conf".text = lifecycle;
      "systemd/user/xdg-desktop-portal-gtk.service.d/lifecycle.conf".text = lifecycle;
      "systemd/user/xdg-desktop-portal-hyprland.service.d/lifecycle.conf".text = lifecycle;
      "systemd/user/xdg-desktop-portal-termfilechooser.service.d/lifecycle.conf".text = lifecycle;

      # Make XDG autostart wait for the portal frontend. Chromium/Electron apps
      # probe the portal once at launch and cache the result; if they start
      # before xdg-desktop-portal has exported the FileChooser interface their
      # open/save dialogs stay broken until the app is restarted. UWSM orders
      # every autostart app After=xdg-desktop-autostart.target, so ordering that
      # target after the portal transitively orders all autostart apps after it.
      # The frontend acquires its D-Bus name only once every portal is
      # registered, so "active" already means FileChooser is answerable. Wants=
      # (not Requires=) keeps autostart working even if the portal fails.
      "systemd/user/xdg-desktop-autostart.target.d/portal.conf".text = ''
        [Unit]
        Wants=xdg-desktop-portal.service
        After=xdg-desktop-portal.service
      '';
    };
}
