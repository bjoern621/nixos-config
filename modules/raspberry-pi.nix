# Raspberry Pi installed from SD card image (docs/raspberry-pi-sd-card.md).
# Board support comes from nixos-hardware in host's flake.

{ ... }:

{
  imports = [
    ./ops-host.nix
    ./sysconf-checkout.nix
    ./homelab/ssh-hardening.nix
    ./tailscale-client.nix
  ];

  # Pi boots via U-Boot extlinux, not GRUB or systemd-boot.
  boot.loader.grub.enable = false;
  boot.loader.systemd-boot.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;

  networking.networkmanager.enable = true;
  users.users.ops.extraGroups = [ "networkmanager" ];

  sysconf.checkout.enable = true;
}
