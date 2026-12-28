{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

# Easy Anti-Cheat Linux v2 (Fortnite) on NixOS.
# EAC accepts only boot chain signed by key Epic trusts, such as CachyOS EAC CA.
# Normal boot stays lanzaboote, signed with own key.
# Specialisation `eac` runs CachyOS-signed kernel and modules from Chaotic Nyx.
# CachyOS-signed systemd-boot under own firmware entry starts it.
let
  espMountPoint = config.boot.loader.efi.efiSysMountPoint;
  firmwareLabel = "NixOS EAC";
  loaderEntry = "eac.conf";

  eacSystem = config.specialisation.eac.configuration.system.build.toplevel;

  installEacBoot = pkgs.writeShellApplication {
    name = "install-eac-boot";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.diffutils
      pkgs.efibootmgr
      pkgs.gawk
      pkgs.util-linux
    ];
    text = builtins.readFile ./install-eac-boot.sh;
  };

  eacInstallService = pkgs.writeShellApplication {
    name = "eac-install-service";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ./eac-install-service.sh;
  };

  # AppImage in store cannot self-update, launcher blocks on outdated version.
  # Current version: https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/stable-target.json
  epicGamesLauncher = pkgs.epic-games-launcher.override {
    fetchurl =
      _:
      pkgs.fetchurl {
        url = "https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/0.131.0%2Bg4f9ec1e/Linux/EpicGamesLauncher-x86_64.AppImage";
        hash = "sha256-+5pDoUDrcXd1MKoAfrYYCLF8iLGzSFmlhq8L4T80YWY=";
      };
  };
in
{
  imports = [
    inputs.chaotic.nixosModules.cachyos-eac
    ../reboot-to-os
  ];

  nixpkgs.overlays = [ inputs.chaotic.overlays.default ];

  chaotic.cachyos-eac.enable = true;

  # Nyx module assumes plain systemd-boot with signed loader in systemd package.
  # Here loader lands in own ESP dir, lanzaboote keeps default entry.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  systemd.package = lib.mkForce pkgs.systemd;

  # Generation with own kernel takes ~210 MB of ESP: main, `rescue` and `eac` initrd plus two kernels.
  # Rebuild writes new one before old ones go, so 1 GiB ESP holds limit + 1.
  boot.lanzaboote.configurationLimit = 3;

  specialisation.eac.configuration =
    { config, ... }:
    {
      # Nyx sets kernel at mkDefault, gaming.nix's zen kernel would win.
      boot.kernelPackages = lib.mkForce pkgs.linuxPackages_cachyos-eac-bin;

      # Signed nvidia-open modules match only this userspace version, Nyx asserts it.
      hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.stable;

      environment.systemPackages = [
        epicGamesLauncher
        eacInstallService
      ];

      # Socket without service binary: every game connect triggers skipped start, socket dies on trigger limit.
      # Path unit starts socket once installer wrote binary.
      systemd.sockets.easyanticheat_eos.wantedBy = lib.mkForce [ ];
      systemd.paths.easyanticheat_eos = {
        wantedBy = [ "multi-user.target" ];
        pathConfig = {
          PathExists = "/usr/local/bin/easyanticheat_eos";
          Unit = "easyanticheat_eos.socket";
        };
      };
    };

  environment.systemPackages = [
    # Appends CachyOS EAC CA to firmware db with lanzaboote's KEK.
    # Skips if already enrolled.
    pkgs.linux_cachyos-eac-bin.enroll
  ];

  # Specialisation inherits this module.
  # Inside it, `specialisation` is empty.
  systemd.services.eac-boot = lib.mkIf (!config.isSpecialisation) {
    description = "Install EAC boot entry on ESP";
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = espMountPoint;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = lib.escapeShellArgs [
        (lib.getExe installEacBoot)
        eacSystem
        "${pkgs.systemd-boot-cachyos-signed}/systemd-bootx64.efi.signed"
        espMountPoint
        loaderEntry
        firmwareLabel
        ../reboot-to-os/select-boot-entry.awk
      ];
    };
  };

  sysconf.rebootTargets.fortnite = {
    bootEntryLabel = firmwareLabel;
    inherit loaderEntry;
    desktopName = "Für Fortnite neu starten";
    comment = "Startet einmal NixOS mit Anti-Cheat-Kernel, danach wieder normal";
    icon = "input-gaming";
    keywords = [
      "fortnite"
      "epic"
      "eac"
      "anticheat"
    ];
  };
}
