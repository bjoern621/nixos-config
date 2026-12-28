{ ... }:

let
  victoriaStacks = import ../../lib/victoria-stacks.nix;
in
{
  imports = [
    ./hardware-configuration.nix
    ./garage.nix
    ../../modules/raspberry-pi.nix
    ../../modules/smokeping.nix
    ../../modules/pi-backup
    ../../modules/sops.nix
    ../../modules/telemetry-agent.nix
    ../../modules/connection-log.nix
    ../../modules/victoria-stack
  ];

  networking.hostName = "pi-4b-hh";

  # Backup target side. See hosts/vmk3s/configuration.nix for the source side.
  #
  # Daily at 03:30 UTC the Pi pulls from vmk3s into
  # /srv/backups/snapshots/<job>/<UTC-stamp>/. Each job uses --link-dest
  # against the previous run for hardlink dedup, then prunes to 30 daily
  # plus 12 weekly snapshots.
  #
  # What is backed up:
  #   bitwarden-pg    old pg_dump of the bitwarden vault DB, 23 November 2026
  #                   (vmk3s:/var/backups/bitwarden/postgres.dump)
  #   bitwarden-pvc   bitwarden namespace PVCs (attachments, nightly pg_dump
  #                   of the vault DB in pvc-*_bitwarden_bitwarden-pg-dumps/)
  #   webdav-pvc      webdav namespace PVCs (Obsidian + GoodNotes vaults)
  #
  # Restore:
  #   Bitwarden DB    newest vault-<date>.dump in
  #                   /srv/backups/snapshots/bitwarden-pvc/latest/pvc-*_bitwarden_bitwarden-pg-dumps/,
  #                   restored by the steps under "Bitwarden" in the README of hh-cluster-infra.
  #   Bitwarden PVCs  copy /srv/backups/snapshots/bitwarden-pvc/latest/pvc-*/
  #                   back under /var/lib/rancher/k3s/storage/ on a fresh node.
  #   WebDAV PVCs     same pattern, from snapshots/webdav-pvc/latest/.
  #
  # Adding a service: add a job below pointing at `k3s-pvcs/` and
  # filtering to the service's namespace. If the service has a database,
  # add a logical-dump module on the source side too.
  #
  # SSH key: the matching private half of the source host's authorizedKeys
  # entry lives at /home/ops/.ssh/backup_pull_id_ed25519 (ops:ops, 0400),
  # deployed out-of-band.

  # External USB drive, LUKS-encrypted, mounted at /srv/backups. To provision:
  #   1. Plug in the drive, identify with `lsblk`.
  #   2. Create one partition.
  #   3. `cryptsetup luksFormat /dev/<part>` (strong passphrase, recorded offline).
  #   4. Key file for the unattended unlock after boot:
  #      `install -d -m 0700 /var/lib/pi-backup`
  #      `dd if=/dev/urandom of=/var/lib/pi-backup/luks.key bs=64 count=1`
  #      `chmod 0400 /var/lib/pi-backup/luks.key`
  #      `cryptsetup luksAddKey /dev/<part> /var/lib/pi-backup/luks.key`
  #   5. `blkid /dev/<part>` -> copy UUID into `deviceUuid` below.
  #   6. `cryptsetup luksOpen --key-file /var/lib/pi-backup/luks.key /dev/<part> backup`
  #      `mkfs.ext4 /dev/mapper/backup`
  #      `cryptsetup luksClose backup`
  #   7. Flip `enable = true` and run `sysconf-reload`.
  services.pi-backup.storage = {
    enable = true;
    deviceUuid = "9584a8ef-2233-49d3-a926-23751fd17dd9";
  };

  services.pi-backup.jobs = {
    bitwarden-pg = {
      host = "vmk3s";
      remoteUser = "root";
      remotePath = "bitwarden/";
      schedule = "*-*-* 03:30:00";
      keepDaily = 30;
      keepWeekly = 12;
    };

    bitwarden-pvc = {
      host = "vmk3s";
      remoteUser = "root";
      remotePath = "k3s-pvcs/";
      extraRsyncArgs = [
        "--include=pvc-*_bitwarden_*/"
        "--include=pvc-*_bitwarden_*/***"
        "--exclude=*"
      ];
      schedule = "*-*-* 03:30:00";
      keepDaily = 30;
      keepWeekly = 12;
    };

    webdav-pvc = {
      host = "vmk3s";
      remoteUser = "root";
      remotePath = "k3s-pvcs/";
      extraRsyncArgs = [
        "--include=pvc-*_webdav_*/"
        "--include=pvc-*_webdav_*/***"
        "--exclude=*"
      ];
      schedule = "*-*-* 03:30:00";
      keepDaily = 30;
      keepWeekly = 12;
    };
  };

  # Local observability stack per the architecture diagram: full store set
  # (VM, VL, VT, 14d) + Grafana. Ingests replicas from vmk3s and homelab
  # over the tailnet; own collector pushes the same fan-out back.
  services.victoria-stack.enable = true;
  services.connection-log.enable = true;

  services.telemetry-agent = {
    enable = true;
    stacks = {
      local = {
        metricsUrl = "http://127.0.0.1:8428/api/v1/write";
        logsUrl = "http://127.0.0.1:9428/insert/opentelemetry/v1/logs";
        tracesUrl = "http://127.0.0.1:10428/insert/opentelemetry/v1/traces";
      };
      inherit (victoriaStacks) vmk3s;
    };
    scrapeConfigs = [
      {
        job_name = "smartctl";
        static_configs = [ { targets = [ "127.0.0.1:9633" ]; } ];
      }
      # Self-monitoring of the local stores and Grafana. Scraped by the
      # agent instead of the stores so the results reach every stack via
      # the standard fan-out, mirroring the cluster collector.
      {
        job_name = "victoria-metrics";
        static_configs = [ { targets = [ "127.0.0.1:8428" ]; } ];
      }
      {
        job_name = "victoria-logs";
        static_configs = [ { targets = [ "127.0.0.1:9428" ]; } ];
      }
      {
        job_name = "victoria-traces";
        static_configs = [ { targets = [ "127.0.0.1:10428" ]; } ];
      }
      {
        job_name = "grafana";
        static_configs = [ { targets = [ "127.0.0.1:3000" ]; } ];
      }
    ];
  };

  # Health of the backup HDD. USB-SATA bridges often hide SMART; exporter
  # reports nothing in that case instead of failing.
  services.prometheus.exporters.smartctl = {
    enable = true;
    listenAddress = "127.0.0.1";
    # Seagate One Touch bridge blocks ATA passthrough (sat and sat,12 both
    # fail). SCSI mode yields health status and capacity only, no
    # temperature or attribute data. Enough for a disk-failing alert.
    # Pinned by-id with explicit type; the auto scan probes with sat and
    # marks the device failed.
    extraFlags = [
      "--smartctl.device=/dev/disk/by-id/usb-Seagate_One_Touch_w_PW_00000000NC1E1WXR-0:0;scsi"
    ];
  };
}
