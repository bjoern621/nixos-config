{ pkgs, ... }:

# Note: the launchers live in home/modules/gaming.nix.
{
  programs.steam = {
    enable = true;
    extraCompatPackages = [ pkgs.proton-ge-bin ];

    # Games run as native Wayland clients.
    # Xwayland only emulates pointer lock and drops it mid-game.
    # A game breaking on Wayland opts out in its launch options:
    # PROTON_ENABLE_WAYLAND=0 or SDL_VIDEO_DRIVER=x11.
    package = pkgs.steam.override {
      extraEnv = {
        # Read by GE-Proton. Valve's Proton ignores it.
        PROTON_ENABLE_WAYLAND = "1";
        # SDL3 name, falls back to X11.
        # SDL2 reads SDL_VIDEODRIVER, older builds of it reject a list.
        SDL_VIDEO_DRIVER = "wayland,x11";
      };
    };
  };

  programs.gamemode.enable = true;

  # Proton takes NT synchronisation from /dev/ntsync when the kernel offers it.
  # The stock nixpkgs kernel leaves NTSYNC out; zen builds it in.
  boot.kernelPackages = pkgs.linuxPackages_zen;
}
