{
  inputs,
  config,
  pkgs,
  ...
}:

let
  hyprlandPkgs = inputs.hyprland.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  # Hyprland runs on glibc of its own nixpkgs pin and dlopens mesa from /run/opengl-driver.
  # Mesa from a newer pin needs newer glibc, GBM fails and the compositor aborts at login.
  # https://wiki.hypr.land/Nix/Hyprland-on-NixOS/
  hardware.graphics.package = hyprlandPkgs.mesa;

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;

    # Patch exposes client min_size/max_size to Lua for floating-size.lua.
    # Patched build misses hyprland.cachix: compiles locally after each Hyprland bump.
    # Hyprland links libinput itself: patched copy touches compositor only, rebuilds nothing else.
    package =
      (inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland.override {
        libinput = hyprlandPkgs.libinput.overrideAttrs (old: {
          # Stock libinput starts two-finger scroll after 150 ms and 1 mm travel only with fingers within 7 mm vertically.
          # Index and middle finger rest ~14 mm apart here, so each scroll waited for 1.5 mm travel of both fingers.
          # Slow scroll lost ~1 s of travel, then scrolled.
          # Patch: two fingers scroll on first movement of either finger, no wait, no travel threshold.
          # Pinch misread as scroll still switches to pinch within first 300 ms.
          # Cost: slower pinch stays scroll; thumb resting beside moving finger scrolls instead of moving pointer.
          # Three and four fingers keep stock detection.
          postPatch = (old.postPatch or "") + ''
            substituteInPlace src/evdev-mt-touchpad-gestures.c \
              --replace-fail "if (first_mm < 1 && second_mm < 1)" \
                "if (tp->gesture.finger_count == 2 && (first_mm > 0 || second_mm > 0)) { tp_gesture_handle_event(tp, GESTURE_EVENT_SCROLL_START, time); return; }
            if (first_mm < 1 && second_mm < 1)"
          '';
        });
      }).overrideAttrs
        (old: {
          patches = (old.patches or [ ]) ++ [ ./hyprland-lua-window-size-limits.patch ];
        });
    portalPackage =
      inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;

    # https://wiki.hypr.land/Useful-Utilities/Systemd-start/#uwsm
    withUWSM = true;
  };

  # Hint electron apps to use wayland
  environment.sessionVariables.NIXOS_OZONE_WL = "1";
}
