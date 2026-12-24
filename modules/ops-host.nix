# Baseline of host run by `ops` admin user: shared modules, account, locale, GitOps sync.
# Cloud hosts log in as root and take modules/server-base.nix.

{ pkgs, ... }:

{
  imports = [
    ./sudo-pwfeedback.nix
    ./scripts/default.nix
    ./sysconf-sudo.nix
    ./sysconf-auto-pull.nix
    ./sysconf-revision.nix
    ./admin-ssh-keys.nix
    ./kitty-terminfo.nix
    ./cleanup.nix
    ./nix-substituter-fallback.nix
    ./attic-pull-system.nix
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "de_DE.UTF-8";
  console.keyMap = "de";

  users.users.ops = {
    isNormalUser = true;
    description = "Operations";
    shell = pkgs.zsh;
    initialPassword = "1234";
    extraGroups = [ "wheel" ];
  };

  programs.zsh.enable = true;

  services.admin-ssh-keys.users = [ "ops" ];

  # Updates enter via CI stable flake.lock PRs (update-flake-locks.yml).
  # Host only converges to origin/main; never computes own revisions.
  sysconf.user = "ops";
  services.sysconf-sudo.users = [ "ops" ];
  services.sysconf-auto-pull = {
    enable = true;
    user = "ops";
  };
  services.sysconf-revision.enable = true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nixpkgs.config.allowUnfree = true;
  system.stateVersion = "25.11";
}
