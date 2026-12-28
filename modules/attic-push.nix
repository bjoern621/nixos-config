{ config, pkgs, ... }:

# Push to the self-hosted Attic cache nix-cache.bjoernblessin.de/system.
# Pulling lives in modules/attic-pull-system.nix, which every host imports.
# The server comes from hh-cluster-infra: atticd on k3s, its files in a folder
# on vmk3s.
#
# attic cache create system
# attic cache configure system --public
# attic cache info system
#
# Push needs a JWT token; watch-store uploads local build outputs as they land.
# Upstream paths (cache.nixos.org) are filtered out by default, so only own
# builds go up.
#
# Change the token: sops secrets/attic.yaml, and the ATTIC_TOKEN secret of the
# GitHub repository, which the flake lock workflow pushes with.
# Seed existing store once: attic push hh:system $(nix path-info --all)

{
  environment.systemPackages = [ pkgs.attic-client ];

  sops.secrets.attic-token.sopsFile = ../secrets/attic.yaml;

  # attic reads $XDG_CONFIG_HOME/attic/config.toml and has no flag to point
  # elsewhere. sops renders the token-bearing config; the service copies it into
  # its runtime dir. A generated config in the Nix store would leak the token
  # world-readable.
  sops.templates."attic.toml" = {
    restartUnits = [ "attic-watch-store.service" ];
    content = ''
      default-server = "hh"

      [servers.hh]
      endpoint = "https://nix-cache.bjoernblessin.de/"
      token = "${config.sops.placeholder.attic-token}"
    '';
  };

  systemd.services.attic-watch-store = {
    description = "Push new store paths to the Attic binary cache";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "simple";
      RuntimeDirectory = "attic-watch-store";
      RuntimeDirectoryMode = "0700";
      # attic wants config at $XDG_CONFIG_HOME/attic/config.toml.
      Environment = "XDG_CONFIG_HOME=/run/attic-watch-store";
      ExecStartPre = "${pkgs.coreutils}/bin/install -Dm400 ${
        config.sops.templates."attic.toml".path
      } /run/attic-watch-store/attic/config.toml";
      ExecStart = "${pkgs.attic-client}/bin/attic watch-store hh:system";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
