{ config, pkgs, ... }:

{
  # See also: https://search.nixos.org/options?channel=25.11&query=keyring

  # GPG CLI available system-wide
  environment.systemPackages = [
    pkgs.gnupg
    pkgs.msmtp
  ];

  # Enable system secrets manager.
  # Allows apps to store credentials (like VSCode Settings Sync Account) securely.
  # Uses GNOME Keyring (other alternatives are Kwallet).
  services.gnome.gnome-keyring.enable = true;

  # Enable GUI for showing stored secrets.
  programs.seahorse.enable = true;

  # pam_gnome_keyring will attempt to automatically unlock the user’s default Gnome keyring upon login.
  # Applied to login PAM service, which greetd login (modules/login-auth.nix) includes for session.
  security.pam.services.login.enableGnomeKeyring = true;

  programs.gnupg.agent = {
    enable = true;
    pinentryPackage = pkgs.pinentry-gnome3;
  };
}
