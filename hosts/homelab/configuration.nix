{
  pkgs,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/sudo-pwfeedback.nix
    ../../modules/scripts/default.nix
    ../../modules/sysconf-sudo.nix
    ../../modules/sysconf-auto-pull.nix
    ../../modules/sysconf-revision.nix
    ../../modules/admin-ssh-keys.nix
    ../../modules/kitty-terminfo.nix
    ../../modules/cleanup.nix
    ../../modules/nix-substituter-fallback.nix
    ../../modules/attic-pull-system.nix
    ../../modules/homelab/vm/hypervisor
    ../../modules/homelab/mounts.nix
    ../../modules/homelab/storage.nix
    ../../modules/homelab/monitoring.nix
    ../../modules/homelab/ssh-hardening.nix
    # Telemetry push targets (vmk3s stores, pi-4b-hh stores) resolve over the
    # tailnet only. Joining needs a one-time `tailscale up` after deploy.
    ../../modules/tailscale-client.nix
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking.hostName = "homelab";
  nixpkgs.hostPlatform = "x86_64-linux";

  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "de_DE.UTF-8";
  console.keyMap = "de";

  services.admin-ssh-keys.users = [ "ops" ];

  sysconf.user = "ops";
  services.sysconf-sudo.users = [ "ops" ];
  services.sysconf-auto-pull = {
    enable = true;
    user = "ops";
  };
  services.sysconf-revision.enable = true;

  users.users.ops = {
    isNormalUser = true;
    description = "Operations";
    shell = pkgs.zsh;
    initialPassword = "1234";
    extraGroups = [
      "wheel"
      "docker"
      "libvirtd"
    ];
  };

  programs.zsh.enable = true;

  virtualisation.docker.enable = true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nixpkgs.config.allowUnfree = true;
  system.stateVersion = "25.11";
}
