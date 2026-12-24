{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/ops-host.nix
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

  networking.hostName = "homelab";
  nixpkgs.hostPlatform = "x86_64-linux";

  users.users.ops.extraGroups = [
    "docker"
    "libvirtd"
  ];

  virtualisation.docker.enable = true;
}
