{ ... }:

# Windows sits on own disk with own ESP.
{
  imports = [ ./reboot-to-os ];

  sysconf.rebootTargets.windows = {
    bootEntryLabel = "Windows Boot Manager";
    desktopName = "In Windows neu starten";
    comment = "Startet einmal Windows, danach wieder NixOS";
    icon = "distributor-logo-windows";
    keywords = [ "windows" ];
  };
}
