# Disk limits of the kubelet on a k3s node.
#
# The kubelet merges extraKubeletConfig over k3s' own defaults.

{ config, lib, ... }:

let
  cfg = config.services.k3s-disk-room;
in
{
  options.services.k3s-disk-room = {
    enable = lib.mkEnableOption "removal of unused images and an early return from disk pressure";

    imagesLeaveAtPercent = lib.mkOption {
      type = lib.types.ints.between 10 95;
      default = 85;
      description = "Disk usage in percent from which the kubelet deletes every unused image, oldest first, until 5 percent more are free.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.k3s.extraKubeletConfig = {
      # An image that no container used for that long goes, however full the disk is.
      # The count starts anew with each restart of k3s.
      imageMaximumGCAge = "168h";
      imageGCHighThresholdPercent = cfg.imagesLeaveAtPercent;
      imageGCLowThresholdPercent = cfg.imagesLeaveAtPercent - 5;

      # Below 5 percent free, the node stops pods and takes no new one
      # until this much is free on top of the 5 percent.
      # With k3s' 10 percent, netcup-g12 stayed closed after the space was back, GitLab with it.
      evictionMinimumReclaim = {
        "nodefs.available" = "1%";
        "imagefs.available" = "1%";
      };
    };
  };
}
