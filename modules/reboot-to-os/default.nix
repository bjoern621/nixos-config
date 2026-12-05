{
  config,
  lib,
  pkgs,
  ...
}:

# Launcher entries that boot another OS once.
# BootNext points firmware at target's boot entry for one boot, then default returns.
# Target loader sharing lanzaboote's menu gets its entry through `loaderEntry` (systemd-boot one-shot).
# Firmware entry matched by exact label.
let
  cfg = config.sysconf.rebootTargets;

  rebootToFirmwareEntry = pkgs.writeShellApplication {
    name = "reboot-to-firmware-entry";
    runtimeInputs = [
      pkgs.efibootmgr
      pkgs.gawk
      pkgs.systemd
    ];
    text = ''
      label=$1
      loaderEntry=''${2:-}
      entry=$(efibootmgr | awk -v label="$label" -f ${./select-boot-entry.awk})
      if [ -z "$entry" ]; then
        echo "The firmware boot list holds no entry labelled \"$label\". Check it with efibootmgr." >&2
        exit 1
      fi
      if [ -n "$loaderEntry" ]; then
        bootctl set-oneshot "$loaderEntry"
      fi
      efibootmgr --quiet --bootnext "$entry"
      systemctl reboot
    '';
  };

  unitName = name: "reboot-to-${name}";

  target = lib.types.submodule {
    options = {
      bootEntryLabel = lib.mkOption {
        type = lib.types.str;
        example = "Windows Boot Manager";
        description = "Label of target's firmware boot entry, exactly as efibootmgr prints it.";
      };
      loaderEntry = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "eac.conf";
        description = "systemd-boot entry the target's loader boots once, for a loader sharing lanzaboote's menu.";
      };
      desktopName = lib.mkOption {
        type = lib.types.str;
        description = "Launcher entry title.";
      };
      comment = lib.mkOption {
        type = lib.types.str;
        description = "Launcher entry description.";
      };
      icon = lib.mkOption {
        type = lib.types.str;
        description = "Icon name, resolved in icon theme.";
      };
      keywords = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Extra launcher search words.";
      };
    };
  };
in
{
  options.sysconf.rebootTargets = lib.mkOption {
    type = lib.types.attrsOf target;
    default = { };
    description = "OSes the launcher boots once. Attr name names unit `reboot-to-<name>`.";
  };

  config = lib.mkIf (cfg != { }) {
    environment.systemPackages = lib.mapAttrsToList (
      name: t:
      pkgs.makeDesktopItem {
        name = unitName name;
        inherit (t) desktopName comment icon;
        exec = "systemctl start --no-block ${unitName name}.service";
        categories = [ "System" ];
        keywords = t.keywords ++ [
          "reboot"
          "neustart"
          "dualboot"
        ];
      }
    ) cfg;

    systemd.services = lib.mapAttrs' (
      name: t:
      lib.nameValuePair (unitName name) {
        description = "Reboot into ${name} once";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.escapeShellArgs (
            [
              (lib.getExe rebootToFirmwareEntry)
              t.bootEntryLabel
            ]
            ++ lib.optional (t.loaderEntry != null) t.loaderEntry
          );
        };
      }
    ) cfg;

    # Writing BootNext needs root.
    # Launcher starts unit as user.
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        var units = ${builtins.toJSON (map (name: "${unitName name}.service") (lib.attrNames cfg))};
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            units.indexOf(action.lookup("unit")) >= 0 &&
            subject.user == "${config.sysconf.user}") {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
