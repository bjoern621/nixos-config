{ config, lib, pkgs, ... }:

# Syncs GNOME Text Editor state (open tabs, unsaved drafts) across every laptop importing this module.
# Each laptop syncs with relay pod in hh-cluster-infra, argocd/applications/syncthing.
# Relay holds changes while a laptop is off.
# Desktop notification once closed editor's session reached relay or arrived from it.
#
# Editor reads drafts at start alone and writes session at close.
# Close editor before switching laptops.
# Editor open on two laptops at once: last close wins, new tabs of the other one lost.
#
# NixOS module, since sops-nix decrypts system-wide.
# Syncthing runs as bjoern's Home Manager user service.

let
  host = config.networking.hostName;
  secretsFile = ../../secrets/syncthing.yaml;
  folderId = "gnome-text-editor";
  # Relay pod's device ID, from its certificate in OpenBao.
  relayId = "JBDWVLY-7V2ILDY-FI46K6M-3QSGAAN-AAILIQR-XVB4T3E-I2JFXWZ-N66LKA7";
  notify = pkgs.writers.writePython3Bin "gnome-text-editor-sync-notify" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./notify.py);
in
{
  sops.secrets = {
    syncthing-cert = {
      sopsFile = secretsFile;
      key = "${host}-cert";
      owner = "bjoern";
    };
    syncthing-key = {
      sopsFile = secretsFile;
      key = "${host}-key";
      owner = "bjoern";
    };
  };

  home-manager.users.bjoern.services.syncthing = {
    enable = true;
    cert = config.sops.secrets.syncthing-cert.path;
    key = config.sops.secrets.syncthing-key.path;

    settings = {
      devices.relay = {
        id = relayId;
        addresses = [ "tcp://syncthing.tail598964.ts.net:22000" ];
      };

      folders.${folderId} = {
        path = "~/.local/share/org.gnome.TextEditor";
        devices = [ "relay" ];
        # Default 10 s delays every sync after save.
        fsWatcherDelayS = 1;
        # Recent-files list changes on every open.
        # Skipped to avoid conflict copies.
        ignorePatterns = [ "recently-used.xbel" ];
      };

      # Relay reachable over tailnet alone.
      options = {
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        urAccepted = -1;
      };
    };
  };

  # Event ids restart with Syncthing.
  # PartOf restarts notifier too, else it waits on stale id.
  home-manager.users.bjoern.systemd.user.services.gnome-text-editor-sync-notify = {
    Unit = {
      Description = "Notify when GNOME Text Editor session synced";
      After = [ "syncthing.service" ];
      PartOf = [ "syncthing.service" ];
    };
    Service = {
      ExecStart = "${lib.getExe notify} ${folderId} ${relayId} ${lib.getExe pkgs.libnotify}";
      # Exits while Syncthing API not up yet.
      Restart = "always";
      RestartSec = 10;
    };
    # WantedBy syncthing.service skips rebuild start: Syncthing itself stays running.
    Install.WantedBy = [ "default.target" ];
  };
}
