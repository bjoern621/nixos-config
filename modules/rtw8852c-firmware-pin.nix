{ lib, pkgs, ... }:

# Realtek RTW8852CE WiFi firmware held at v0.27.129.4.
# linux-firmware 20261124 ships v0.27.138.1.
# That firmware crashes every few seconds (rtw89 "SER catches error: 0x4000", fw PC 0x20150b6a).
# Each crash restarts card.
# Disassoc after restart loops forever in rtw89_core_free_sta_pending_forbid_ba.
# RCU stall, then panic and reboot via kernel-crash-reboot.nix (2026-12-05 15:19, 2026-12-06 15:58).
# Drop once linux-firmware ships rtw89/rtw8852c_fw-2.bin newer than v0.27.138.1 and its boot logs no "SER catches".

let
  fw = pkgs.fetchurl {
    # Last commit before "rtw89: 8852c: update fw to v0.27.138.1".
    # Same blob as linux-firmware 20261019.
    url = "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/f9c84ebaefbf22f30a5a327aef97884be5ed5e22/rtw89/rtw8852c_fw-2.bin";
    hash = "sha256-kW6H0UcLzlQAcS9T1BmuaKD0TYWGcMV+EY1PCx2JxbQ=";
  };
in
{
  # hiPrio: firmware buildEnv keeps this copy over linux-firmware's on path collision.
  hardware.firmware = lib.mkBefore [
    (lib.hiPrio (
      pkgs.runCommand "rtw8852c-firmware-pin" { } ''
        install -Dm644 ${fw} $out/lib/firmware/rtw89/rtw8852c_fw-2.bin
      ''
    ))
  ];
}
