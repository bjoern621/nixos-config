{
  description = "fractal host (gaming desktop) - full input set";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # Master commit with T3 Code 0.1.17, prebuilt on cache.nixos.org.
    # home/modules/t3code.nix takes channel version once it catches up.
    nixpkgs-t3code.url = "github:nixos/nixpkgs/8c8dde0884";

    # No nixpkgs.follows: cachix serves only builds against hyprland's own nixpkgs pin,
    # and unstable stdenv or glaze drift breaks the hypr stack.
    hyprland.url = "github:hyprwm/Hyprland";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-search-tv = {
      url = "github:3timeslazy/nix-search-tv";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Prebuilt nix-index database (weekly), avoids local index build
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    quickshell = {
      url = "github:quickshell-mirror/quickshell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ttydnd = {
      url = "github:bjoern621/ttydnd";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixd = {
      url = "github:nix-community/nixd";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # CachyOS-signed EAC kernel, its signed NVIDIA modules and signed systemd-boot.
    # Overlay builds on fractal's own nixpkgs, so Nyx's cache stays unused.
    chaotic = {
      url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # The app package plus the kmsgrab CAP_SYS_ADMIN wrapper module.
    #
    # No nixpkgs.follows: the release workflow builds mirrorme against the revision
    # the flake pins itself, and the screen-sharing Attic cache serves that build
    # (modules/attic-pull-screen-sharing.nix).
    mirrorme.url = "github:bjoern621/MirrorMe";
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      ...
    }@inputs:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      customLib = import ../../lib/customLib.nix { inherit pkgs; };

      baseModules = [
        ./configuration.nix

        {
          # https://wiki.hypr.land/Nix/Cachix/
          nix.settings = {
            extra-substituters = [ "https://hyprland.cachix.org" ];
            extra-trusted-substituters = [ "https://hyprland.cachix.org" ];
            extra-trusted-public-keys = [
              "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
            ];
          };
        }

        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.users.bjoern = import ./home.nix;
          home-manager.extraSpecialArgs = { inherit inputs customLib; };
        }
      ];

      mkSystem =
        modules:
        nixpkgs.lib.nixosSystem {
          modules = baseModules ++ modules;

          specialArgs = { inherit inputs customLib; }; # https://wiki.hypr.land/Nix/Hyprland-on-NixOS/
        };
    in
    {
      nixosConfigurations.fractal = mkSystem [ ];

      # What CI builds.
      # The machine's hardware-configuration.nix reaches the repo only on the machine
      # (the committed file is a placeholder), so a runner needs the stub.
      nixosConfigurations.fractal-ci = mkSystem [ ../../modules/ci-hardware-stub.nix ];

    };
}
