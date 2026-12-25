{
  config,
  lib,
  pkgs,
  ...
}:

# Deletes the log files of pods by age. The kubelet deletes them by size alone,
# so a pod that logs little would keep its lines on this disk for months.
# The log stores hold a copy (hh-cluster-infra, argocd/applications/observability).

let
  cfg = config.services.pod-log-age;
  # A file closes halfway, so that its first line reaches the age limit while the pod writes into another one.
  closeAfter = cfg.days / 2 - 1;
  # The run once a day adds up to one day.
  deleteAfter = cfg.days - 1;

  script = pkgs.writeShellApplication {
    name = "pod-log-age";
    runtimeInputs = [
      config.services.k3s.package
      pkgs.gzip
    ];
    text = ''
      close_day=$(date -d '-${toString closeAfter} days' +%F)
      delete_day=$(date -d '-${toString deleteAfter} days' +%F)

      # Containers that still write, by the path of their log file.
      declare -A writer
      ids=$(k3s crictl ps --quiet)
      for id in $ids; do
        # A container that ended since the listing has no writer any more.
        path=$(k3s crictl inspect --output go-template --template '{{.status.logPath}}' "$id") || continue
        writer[$path]=$id
      done

      failed=0
      shopt -s nullglob
      for file in ${lib.concatMapStringsSep " " (ns: "/var/log/pods/${ns}_*/*/*.log*") cfg.namespaces}; do
        # Each line opens with its time. The kubelet compresses the files that it closes.
        first_day=$(zcat -f -- "$file" | head -c 10) || true
        [[ $first_day ]] || continue

        id=''${writer[$file]:-}
        if [[ $id ]]; then
          [[ ! $first_day > $close_day ]] || continue
          # The kubelet's own steps for a full file, its name included.
          closed=$file.$(date +%Y%m%d-%H%M%S)
          if ! mv -- "$file" "$closed"; then
            failed=1
            continue
          fi
          if ! k3s crictl logs --reopen "$id"; then
            mv -- "$closed" "$file" || true
            failed=1
            continue
          fi
          echo "closed $closed"
          file=$closed
        fi

        if [[ ! $first_day > $delete_day ]]; then
          if rm -- "$file"; then
            echo "deleted $file"
          else
            failed=1
          fi
        fi
      done
      # Ends the unit in the failed state, after every file had its turn.
      exit "$failed"
    '';
  };
in
{
  options.services.pod-log-age = {
    enable = lib.mkEnableOption "deletion of pod log files by age";

    days = lib.mkOption {
      type = lib.types.ints.between 4 365;
      default = 14;
      description = "Age that no line in a pod's log files passes.";
    };

    namespaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      example = [ "peerdrop" ];
      description = "Namespaces whose pods the limit covers, as shell patterns.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.pod-log-age = {
      description = "Delete old log files of pods";
      after = [ "k3s.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe script;
      };
    };

    systemd.timers.pod-log-age = {
      description = "Delete old log files of pods once a day";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "04:30";
        Persistent = true;
      };
    };
  };
}
