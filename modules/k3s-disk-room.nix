# Keeps room on the disk of a k3s node: unused images and old k3s versions go.
#
# The kubelet merges extraKubeletConfig over k3s' own defaults.

{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.k3s-disk-room;

  oldVersions = pkgs.writeShellApplication {
    name = "k3s-old-versions";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      data=/var/lib/rancher/k3s/data
      # k3s holds this lock while it unpacks a version and moves the links.
      exec 9>>"$data/.lock"
      flock 9

      if [[ ! -d $data/current/bin ]]; then
        echo "$data/current names no version, so nothing gets deleted" >&2
        exit 1
      fi

      # Versions to keep, by the name of their folder.
      declare -A keep
      note() {
        [[ $1 == "$data"/* ]] || return 0
        local name=''${1#"$data"/}
        keep[''${name%%/*}]=1
      }

      shopt -s nullglob
      for link in "$data"/{current,previous,cni/cni}; do
        note "$(readlink "$link")"
      done
      # A container's shim runs from the version that started the container, across every update since.
      for exe in /proc/[0-9]*/exe; do
        note "$(readlink "$exe" || true)"
      done
      # containerd drops a running container at its next start once the shim named here is gone.
      for file in /run/k3s/containerd/io.containerd.runtime.v2.task/*/*/shim-binary-path; do
        note "$(cat "$file" 2>/dev/null || true)"
      done

      for dir in "$data"/*/; do
        dir=''${dir%/}
        name=''${dir##*/}
        # A version's folder carries a SHA-256. "-tmp" marks one that k3s never finished unpacking.
        [[ ! -L $dir && $name =~ ^[0-9a-f]{64}(-tmp)?$ ]] || continue
        [[ ! ''${keep[$name]:-} ]] || continue
        rm -r -- "$dir"
        echo "deleted $dir"
      done
    '';
  };
in
{
  options.services.k3s-disk-room = {
    enable = lib.mkEnableOption "removal of unused images and old k3s versions, and an early return from disk pressure";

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

    # Each k3s version unpacks its programs into a folder of its own, 310 MB, and deletes none.
    systemd.services.k3s-old-versions = {
      description = "Delete k3s versions that nothing uses";
      unitConfig.ConditionPathIsDirectory = "/var/lib/rancher/k3s/data";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe oldVersions;
      };
    };
    systemd.timers.k3s-old-versions = {
      description = "Delete k3s versions that nothing uses once a day";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        # After the nightly update of the host (sysconf-auto-pull).
        OnCalendar = "05:00";
        Persistent = true;
      };
    };
  };
}
