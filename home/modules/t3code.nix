{
  inputs,
  pkgs,
  lib,
  customLib,
  ...
}:

let
  pinned = inputs.nixpkgs-t3code.legacyPackages.${pkgs.stdenv.hostPlatform.system}.t3code;
  # Channel version wins once it catches up with pin.
  t3code = if lib.versionOlder pkgs.t3code.version pinned.version then pinned else pkgs.t3code;

  # `tailscale serve` on fractal forwards tailnet port 3773 to this port.
  # Without T3CODE_PORT, T3 Code takes first free port from 3773 up. tailscaled listening on 3773 shifts it.
  t3codeFixedPort = customLib.wrapWithPrivateDeps t3code {
    bin = "t3code-desktop";
    env.T3CODE_PORT = "3774";
  };
in
{
  # nixpkgs wrapper adds codex, gh and git to PATH and turns telemetry off.
  # nixpkgs wrapper leaves claude-code out. T3 Code finds wrapped claude from claude-code.nix on session PATH.
  home.packages = [ t3codeFixedPort ];
}
