{ config, ... }:

# Syncs GNOME Text Editor state (open tabs, unsaved drafts) between nixos and fractal.
# Both laptops sync through relay pod in hh-cluster-infra, argocd/applications/syncthing.
# Relay holds changes while other laptop is off.
#
# Editor reads drafts at start alone and writes session at close.
# Close editor before switching laptops.
# Editor open on both at once: last close wins, other laptop's new tabs lost.
#
# NixOS module, since sops-nix decrypts system-wide.
# Syncthing runs as bjoern's Home Manager user service.

let
  host = config.networking.hostName;
  secretsFile = ../secrets/syncthing.yaml;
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
      # Relay pod's device ID, from its certificate in OpenBao.
      devices.relay = {
        id = "JBDWVLY-7V2ILDY-FI46K6M-3QSGAAN-AAILIQR-XVB4T3E-I2JFXWZ-N66LKA7";
        addresses = [ "tcp://syncthing.tail598964.ts.net:22000" ];
      };

      folders.gnome-text-editor = {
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
}
