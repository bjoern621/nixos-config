{ pkgs, ... }:

# CachyOS on own disk, booted only into its EAC kernel for Easy Anti-Cheat Linux v2 games (Fortnite).
# Firmware starts CachyOS-signed systemd-boot through "CachyOS EAC" entry, which CachyOS side creates.
let
  # Fingerprint from PKGBUILD of cachyos-eac-signing-key.
  caFingerprint = "2decb6430e3ad1221a4e6fd32000297f13be51dc76ab76f41f26fe44c5e836ad";

  caPem = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/CachyOS/CachyOS-PKGBUILDS/fbccd64894c34cf506d300eeb070e345bb8c1198/eac/cachyos-eac-signing-key/cachyos-eac-ca.crt";
    hash = "sha256-lo6+Tv8LhWElrsCegq+Ek0nhW9PKcB6Yft0C02RDCLs=";
  };

  caDer = pkgs.runCommand "cachyos-eac-ca.der" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    openssl x509 -in ${caPem} -outform DER -out $out
    echo "${caFingerprint}  $out" | sha256sum -c
  '';
in
{
  imports = [ ./reboot-to-os ];

  # Appending to db needs KEK, which only NixOS holds (lanzaboote keys in /var/lib/sbctl).
  # `sbctl enroll-keys --custom` reads this dir, same path CachyOS package uses.
  systemd.tmpfiles.rules = [
    "L+ /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der - - - - ${caDer}"
  ];

  sysconf.rebootTargets.cachyos = {
    bootEntryLabel = "CachyOS EAC";
    desktopName = "In CachyOS neu starten";
    comment = "Startet einmal CachyOS für Fortnite, danach wieder NixOS";
    icon = "epic-games";
    keywords = [
      "cachyos"
      "fortnite"
      "epic"
    ];
  };
}
