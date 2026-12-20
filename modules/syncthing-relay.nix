{ config, ... }:

# Syncthing between bjoern's laptops, through relay pod in hh-cluster-infra, argocd/applications/syncthing.
# Relay holds changes while a laptop is off.
# Each synced app imports this file and adds its folder in a module of its own, devices = [ "relay" ].
# New folder also needs its entry in relay's manifests/config.xml.
#
# NixOS module, since sops-nix decrypts system-wide.
# Syncthing runs as bjoern's Home Manager user service.

let
  host = config.networking.hostName;
  secretsFile = ../secrets/syncthing.yaml;
  # Relay pod's device ID, from its certificate in OpenBao.
  relayId = "JBDWVLY-7V2ILDY-FI46K6M-3QSGAAN-AAILIQR-XVB4T3E-I2JFXWZ-N66LKA7";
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
