{
  config,
  lib,
  pkgs,
  ...
}:

let
  discord = pkgs.discord.override { inherit (config.discord) commandLineArgs; };

  # Discord updater finds no modules in store layout, startup fails on `discord_desktop_core`.
  # Backport of NixOS/nixpkgs@6199c76f81d2.
  # Drop once nixos-unstable carries it.
  unwrappedDiscord = discord.unwrappedDiscord.overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.jq ];
    postInstall = ''
      for app in $out/opt/*/; do
        jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
          "$app/resources/build_info.json" > build_info.json
        install -m444 build_info.json "$app/resources/build_info.json"
      done
    ''
    + (old.postInstall or "");
  });
in
{
  options.discord.commandLineArgs = lib.mkOption {
    type = lib.types.str;
    default = "";
    description = "Flags passed to Discord at launch.";
  };

  config.home.packages = [
    (discord.override { inherit unwrappedDiscord; })
  ];
}
