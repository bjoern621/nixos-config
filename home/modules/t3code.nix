{
  inputs,
  pkgs,
  lib,
  ...
}:

let
  pinned = inputs.nixpkgs-t3code.legacyPackages.${pkgs.stdenv.hostPlatform.system}.t3code;
  # Channel version wins once it catches up with pin.
  t3code = if lib.versionOlder pkgs.t3code.version pinned.version then pinned else pkgs.t3code;
in
{
  # Wrapper adds codex, gh and git to PATH and turns telemetry off.
  # Wrapper leaves claude-code out. T3 Code finds wrapped claude from claude-code.nix on session PATH.
  home.packages = [ t3code ];
}
