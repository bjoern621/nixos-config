{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/raspberry-pi.nix
    ../../modules/telemetry-agent.nix
  ];

  networking.hostName = "pi-3b-bu";

  # Pi 3B has 1 GB RAM.
  # Evaluating this flake in sysconf-auto-pull needs more beside running system.
  # zram first, swapfile on card takes overflow.
  zramSwap.enable = true;
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 2048;
    }
  ];
  # SD image starts full and grows its root partition on first boot.
  systemd.services.mkswap-var-lib-swapfile.after = [ "expand-root-partition.service" ];

  services.telemetry-agent = {
    enable = true;
    stacks = import ../../lib/victoria-stacks.nix;
  };
}
