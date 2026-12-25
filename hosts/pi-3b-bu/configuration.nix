{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/raspberry-pi.nix
  ];

  networking.hostName = "pi-3b-bu";

  # Keep the NixOS PAM wrapper used by SSH account checks available on the image.
  security.wrappers.unix_chkpwd.enable = true;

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

  fileSystems."/srv/usb" = {
    device = "/dev/disk/by-uuid/7c887d9a-6296-49d8-84be-29557904053f";
    fsType = "ext4";
    options = [ "nofail" ];
  };

}
