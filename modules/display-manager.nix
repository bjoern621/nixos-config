{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Shared visual face (LoginPanel.qml) and design tokens live in the Quickshell
  # lock config and are the single source of truth. They are copied into the SDDM
  # theme at build time so the login screen and the session lock stay identical.
  # See home/modules/quickshell/config/lock/LoginPanel.qml.
  lockShared = ../home/modules/quickshell/config/lock;

  sddm-beach-theme = pkgs.stdenvNoCC.mkDerivation {
    pname = "sddm-beach-theme";
    version = "1.0";
    src = ./sddm-theme/theme;
    dontBuild = true;
    installPhase = ''
      themeDir="$out/share/sddm/themes/beach-clock"
      mkdir -p "$themeDir"

      # Theme-specific files: Main.qml, Globals.qml, qmldir, metadata.desktop, theme.conf.
      cp -r $src/* "$themeDir/"

      # Shared face and design tokens from the lock config.
      install -m644 \
        ${lockShared}/LoginPanel.qml \
        ${lockShared}/Colors.qml \
        ${lockShared}/Typography.qml \
        ${lockShared}/Spacing.qml \
        ${lockShared}/Label.qml \
        ${lockShared}/TintedIcon.qml \
        ${lockShared}/Spinner.qml \
        ${lockShared}/FadeBehavior.qml \
        ${lockShared}/SquishBehavior.qml \
        "$themeDir/"
      cp -r ${lockShared}/icons "$themeDir/"
    '';
  };

in
{
  services.displayManager.enable = true;
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
    wayland.compositor = "kwin";
    theme = "beach-clock";
    extraPackages = with pkgs.kdePackages; [
      qt5compat
      pkgs.bibata-cursors
    ];
    settings.Theme = {
      CursorTheme = "Bibata-Modern-Ice";
      CursorSize = 24;
    };
  };

  # Weston (SDDM's Wayland compositor) doesn't read SDDM's Theme block, so
  # export the cursor here too.
  systemd.services.display-manager.environment = {
    XCURSOR_THEME = "Bibata-Modern-Ice";
    XCURSOR_SIZE = "24";
  };

  environment.systemPackages = [
    sddm-beach-theme
    pkgs.bibata-cursors
  ];

  imports = [ ./login-auth.nix ];
  security.loginAuth.services.sddm.startsSession = true;

  # Clear SDDM's QML cache so theme changes apply, and disable KWin's
  # shakecursor effect for the sddm user.
  system.activationScripts.sddm-clear-cache = ''
        rm -rf /var/lib/sddm/.cache/sddm-greeter-qt6/qmlcache

        mkdir -p /var/lib/sddm/.config
        cat <<EOF > /var/lib/sddm/.config/kwinrc
    [Plugins]
    shakecursorEnabled=false
    EOF
        chown -R sddm: /var/lib/sddm/.config
  '';
}
