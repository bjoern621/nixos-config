{
  config,
  lib,
  pkgs,
  ...
}:

# Lends fractal to the pidgemail GitLab group as CI runner through `ci-runners`.
# Everything here stays inert until `ci-runners up`.
let
  # Second SSD. Images and caches outgrow the system SSD.
  ciRoot = "/games/ci";
  cacheDir = "${ciRoot}/cache";
  # Chroot store (`--store`) of fractal's Nix jobs. Root owns it, host's own store and profiles stay out of reach.
  nixStoreDir = "${ciRoot}/nix";
  # What no job used for that long goes.
  keepDays = 7;
  # Limit of all build folders together. A busy one holds up to 18 GB, mostly image build steps and packages.
  # A busy day fills more than the limit. The daily prune then keeps the last used ones warm, and the rest start over.
  buildFoldersMaxGB = 80;
  netns = "docker-ci";
  netnsPath = "/run/netns/${netns}";
  ciDaemonConfig = (pkgs.formats.json { }).generate "docker-ci-daemon.json" (
    config.virtualisation.docker.daemon.settings
    // {
      hosts = [ "unix:///run/docker-ci.sock" ];
      data-root = "${ciRoot}/docker";
      exec-root = "/run/docker-ci";
      pidfile = "/run/docker-ci.pid";
      cgroup-parent = "gitlab-ci.slice";
    }
  );
  ciPrune = pkgs.writeShellApplication {
    name = "docker-ci-prune";
    runtimeInputs = [
      config.virtualisation.docker.package
      pkgs.coreutils
      pkgs.findutils
    ];
    text = ''
      # Runner creates job containers before starting them; until= keeps those.
      docker container prune -f --filter until=24h
      # Anonymous volumes, such as the database of a finished job.
      docker volume prune -f
      # until= counts from the pull, since docker-ci keeps images in containerd's store.
      # An image in steady use gets pulled again once a week.
      docker image prune -a -f --filter until=${toString (keepDays * 24)}h
      docker builder prune -f --filter until=${toString (keepDays * 24)}h

      # Build folders, one volume per slot and project, the last used one first.
      # The next job on a deleted one clones and downloads again.
      oldest=$(date -d '-${toString keepDays} days' +%s)
      folders=$(
        docker volume ls -q --filter label=com.gitlab.gitlab-runner.managed=true | while read -r volume; do
          path=$(docker volume inspect -f '{{.Mountpoint}}' "$volume") || continue
          # Every job writes into .git and <project>.tmp.
          # find and du fail on a file that a running job deletes under them, and still print the rest.
          used=$(find "$path" -maxdepth 3 -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1) || true
          [[ $used ]] || continue
          echo "''${used%.*} $volume $path"
        done | sort -rn
      )
      total=0
      while read -r used volume path; do
        [[ $volume ]] || continue
        size=$(du -sm "$path" 2>/dev/null | cut -f1) || true
        if ((used >= oldest && total + size <= ${toString (buildFoldersMaxGB * 1000)})); then
          total=$((total + size))
        # Docker refuses while a job holds the volume.
        elif docker volume rm "$volume" >/dev/null; then
          echo "deleted $volume, $size MB, last used $(date -d "@$used" '+%F %H:%M')"
        else
          total=$((total + size))
        fi
      done <<<"$folders"
      echo "kept $total MB of build folders"
    '';
  };
  ciRunners = pkgs.writeShellApplication {
    name = "ci-runners";
    # docker comes from the system, since it has to match the daemon.
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.glab
      pkgs.gnugrep
      pkgs.gnused
    ];
    runtimeEnv = {
      CACHE_DIR = cacheDir;
      NIX_STORE_DIR = nixStoreDir;
    };
    text = builtins.readFile ./ci-runners.sh;
  };
  # The window stays open: `down` waits for running jobs and prints its progress.
  ciRunnersToggle = pkgs.makeDesktopItem {
    name = "ci-runners-toggle";
    desktopName = "CI-Runner umschalten";
    comment = "Leiht fractal der pidgemail-Gruppe als GitLab-Runner oder holt ihn zurück";
    exec = "kitty --hold --title CI-Runner ci-runners toggle";
    icon = "gitlab";
    categories = [ "Development" ];
    keywords = [
      "ci"
      "gitlab"
      "runner"
      "pidgemail"
    ];
  };
in
{
  environment.systemPackages = [
    ciRunners
    ciRunnersToggle
  ];

  # Every job slot mounts cacheDir at /cache. Nothing caps its size, so the timer below prunes it.
  systemd.services.gitlab-ci-cache-prune = {
    description = "Drop CI cache archives no job has read for ${toString keepDays} days";
    unitConfig = {
      RequiresMountsFor = [ ciRoot ];
      # docker-ci creates cacheDir on its first start.
      ConditionPathIsDirectory = cacheDir;
    };
    serviceConfig.Type = "oneshot";
    script = ''
      ${pkgs.findutils}/bin/find ${cacheDir} -type f -atime +${toString keepDays} -delete
      ${pkgs.findutils}/bin/find ${cacheDir} -mindepth 1 -type d -empty -delete
    '';
  };
  systemd.timers.gitlab-ci-cache-prune = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true;
    };
  };

  # Build folders and every image version that jobs pulled pile up with no cap.
  systemd.services.docker-ci-prune = {
    description = "Delete old containers, build folders and images of the CI Docker daemon";
    after = [ "docker-ci.service" ];
    environment = {
      DOCKER_HOST = "unix:///run/docker-ci.sock";
      # The decimal point of find's timestamps, for sort.
      LC_ALL = "C";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe ciPrune;
      Slice = "gitlab-ci.slice";
      IOSchedulingClass = "idle";
    };
  };
  # Runs with the daemon alone, which `ci-runners` starts and stops.
  # A calendar time would fall into hours when the daemon is down.
  systemd.timers.docker-ci-prune = {
    description = "Prune the CI Docker daemon after its start and once a day";
    wantedBy = [ "docker-ci.service" ];
    partOf = [ "docker-ci.service" ];
    after = [ "docker-ci.service" ];
    timerConfig = {
      OnActiveSec = "2min";
      OnUnitActiveSec = "1d";
    };
  };

  services.openssh = {
    enable = true;
    ports = [ 22 ];
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ "bjoern" ];
    };
  };
  # Off after every boot; `ci-runners up` starts it.
  systemd.services.sshd.wantedBy = lib.mkForce [ ];
  users.users.bjoern.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKjTT3sunIot4AmUwDX3NbdS44g+oz9/enIXuxH2knmq"
  ];
  networking.firewall.interfaces.enp113s0.allowedTCPPorts = [ 22 ];

  security.sudo.extraRules = [
    {
      users = [ "bjoern" ];
      commands =
        map
          (action: {
            command = "/run/current-system/sw/bin/systemctl ${action}";
            options = [ "NOPASSWD" ];
          })
          [
            "start sshd.service"
            "stop sshd.service"
            "start docker-ci.service"
            "stop docker-ci.service"
          ];
    }
  ];

  # CI Docker daemon in network namespace of its own.
  # Each container adds veth plus IPv6 link-local address to daemon's namespace.
  # In root namespace, Chrome aborts requests in flight with ERR_NETWORK_CHANGED on every such change.
  # pasta carries egress over host sockets: root namespace sees no link or address of CI.
  systemd.services.docker-ci-netns = {
    description = "Network namespace of the CI Docker daemon";
    partOf = [ "docker-ci.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Clears a namespace that a crash left behind.
      ExecStartPre = "-${pkgs.iproute2}/bin/ip netns delete ${netns}";
      ExecStart = "${pkgs.iproute2}/bin/ip netns add ${netns}";
      ExecStop = "${pkgs.iproute2}/bin/ip netns delete ${netns}";
    };
  };
  systemd.services.docker-ci-pasta = {
    description = "Internet access for the CI Docker daemon's network namespace";
    bindsTo = [ "docker-ci-netns.service" ];
    after = [ "docker-ci-netns.service" ];
    partOf = [ "docker-ci.service" ];
    serviceConfig = {
      Slice = "gitlab-ci.slice";
      Restart = "on-failure";
      RestartSec = 2;
      # No port forwarding either way.
      # Without --no-map-gw, a job reaches the host's loopback services through the gateway address.
      # Started as root, pasta drops to nobody, which may not enter a namespace that root owns.
      ExecStart = "${pkgs.passt}/bin/pasta --foreground --quiet --runas 0 --config-net --no-map-gw -t none -u none -T none -U none --netns ${netnsPath}";
    };
  };
  systemd.services.docker-ci = {
    description = "Docker daemon for CI jobs";
    requires = [
      "docker-ci-netns.service"
      "docker-ci-pasta.service"
    ];
    after = [
      "docker-ci-netns.service"
      "docker-ci-pasta.service"
    ];
    inherit (config.systemd.services.docker) path;
    # /games mounts with nofail.
    # Unmounted, dockerd would fill empty mountpoint on system SSD.
    unitConfig.RequiresMountsFor = [ ciRoot ];
    # Mirrors docker.service from the Docker package.
    serviceConfig = {
      Type = "notify";
      # Not tmpfiles: at boot, systemd-tmpfiles-setup can run before nofail mount of /games.
      ExecStartPre = "${pkgs.coreutils}/bin/install -d -m 0755 ${cacheDir} ${nixStoreDir}";
      ExecStart = "${config.virtualisation.docker.package}/bin/dockerd --config-file=${ciDaemonConfig}";
      ExecReload = "${pkgs.procps}/bin/kill -s HUP $MAINPID";
      NetworkNamespacePath = netnsPath;
      Slice = "gitlab-ci.slice";
      Restart = "on-failure";
      LimitNPROC = "infinity";
      LimitCORE = "infinity";
      TasksMax = "infinity";
      Delegate = true;
      KillMode = "process";
      OOMScoreAdjust = -500;
    };
  };

  # Holds the CI daemon, its egress and, through its `cgroup-parent`, every container it starts.
  # Caps all jobs together, yields CPU to desktop.
  # fractal has 30 GB: 12 for CI, 8 for the Nix daemon (configuration.nix), 10 for the desktop.
  # Past MemoryMax the kernel ends a process of a job and leaves the desktop alone.
  # zram keeps swapped pages in the same memory, so swap needs a cap of its own.
  # Without MemoryHigh, which only slows the jobs: past it, all of them stood still until their timeouts.
  systemd.slices.gitlab-ci.sliceConfig = {
    MemoryMax = "12G";
    MemorySwapMax = "2G";
    CPUWeight = 20;
  };
}
