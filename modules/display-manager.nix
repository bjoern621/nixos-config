{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

# Login screen.
# greetd runs Hyprland of its own as user `greeter`, with Quickshell greeter (home/modules/quickshell/config/greeter.qml) inside.
# Greeter shows session-lock panel and user session's volume and brightness OSDs.
# Login authenticates through security.loginAuth (modules/login-auth.nix).

let
  system = pkgs.stdenv.hostPlatform.system;
  hyprland = config.programs.hyprland.package;
  quickshell = inputs.quickshell.packages.${system}.default;
  volumeStep = import ../home/modules/hyprland/volume-step.nix { inherit pkgs; };

  # Greeter offers this account alone.
  loginUser = "bjoern";

  # greetd connects session output to tty1.
  # tty1 shows whenever no compositor or splash holds display: greeter start, login, shutdown.
  toJournal = tag: "${pkgs.systemd}/bin/systemd-cat --identifier=${tag}";

  # Starts services.displayManager.defaultSession, for greeter login and autologin alike.
  # Desktop file keeps command (uwsm start ...) in step with programs.hyprland.
  startSession = pkgs.writeShellScript "login-session" ''
    exec ${toJournal "login-session"} /bin/sh -c "$(${pkgs.gnused}/bin/sed -n 's/^Exec=//p' ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions/${config.services.displayManager.defaultSession}.desktop)"
  '';

  # greeter.qml imports lock and island trees by relative path.
  # Import outside config root fails.
  # All three get copied into one root.
  qsConfig = ../home/modules/quickshell/config;
  greeterConfig = pkgs.runCommand "quickshell-greeter-config" { } ''
    mkdir $out
    cp ${qsConfig + "/greeter.qml"} $out/greeter.qml
    cp -r ${qsConfig + "/lock"} $out/lock
    cp -r ${qsConfig + "/dynamic-island"} $out/dynamic-island
  '';

  # Ends greeter Hyprland once Quickshell exits.
  # greeter.qml exits Hyprland itself after launch, while session lock still covers screen.
  # This line covers crash.
  # greetd then exits with error.
  # systemd restarts it.
  greeterShell = pkgs.writeShellScript "greeter-shell" ''
    quickshell -p ${greeterConfig}/greeter.qml
    hyprctl dispatch 'hl.dsp.exit()'
  '';

  # Shared with user session: monitor layout, keyboard, cursor, media and brightness keys, OSD over session lock.
  # Lid bind of monitors.lua calls edp-refresh-rate, absent here: refresh rate stays at value read on start.
  greeterHyprlandConfig = pkgs.writeText "greeter-hyprland.lua" ''
    dofile("${../home/modules/hyprland/monitors.lua}")
    dofile("${../home/modules/hyprland/settings/input.lua}")
    dofile("${../home/modules/hyprland/mouse-cursor.lua}")
    dofile("${../home/modules/hyprland/media-keys.lua}")
    dofile("${../home/modules/hyprland/brightness-keys.lua}")
    dofile("${../home/modules/hyprland/no_update_notice.lua}")
    dofile("${../home/modules/quickshell/layerrules.lua}")

    -- Watchdog warning: greetd starts Hyprland without start-hyprland.
    hl.config({
        misc = {
            disable_hyprland_logo = true,
            disable_splash_rendering = true,
            disable_watchdog_warning = true,
            background_color = "0x000000",
        },
    })

    hl.on("hyprland.start", function()
        hl.exec_cmd("${greeterShell}")
    end)
  '';

  # Binds and Quickshell inherit this environment from Hyprland.
  # Home of `greeter` (/var/empty) stays read-only.
  # Writable XDG dirs live in runtime dir.
  greeterSession = pkgs.writeShellScript "greeter-session" ''
    export PATH=${
      lib.makeBinPath [
        hyprland
        quickshell
        volumeStep
        pkgs.brightnessctl
        pkgs.playerctl
        pkgs.wireplumber
      ]
    }:$PATH
    export XDG_CACHE_HOME=$XDG_RUNTIME_DIR/cache
    export XDG_DATA_HOME=$XDG_RUNTIME_DIR/data
    export XDG_STATE_HOME=$XDG_RUNTIME_DIR/state
    export GREETER_USER=${loginUser}
    export GREETER_SESSION=${startSession}
    exec ${toJournal "greeter-session"} Hyprland -c ${greeterHyprlandConfig}
  '';

  splash = config.boot.plymouth.enable;
  plymouth = "${config.boot.plymouth.package}/bin/plymouth";

  # Fills progress bar (on_status in modules/fancy-boot/ccpenguin/ccpenguin.script), then frees display for Hyprland.
  # plymouthd stays alive: kernel blanks display once owner of shown frame exits.
  releaseSplash = pkgs.writeShellScript "release-splash" ''
    ${plymouth} --ping || exit 0
    ${plymouth} update --status=login-screen
    sleep 0.4
    ${plymouth} deactivate
  '';

  # Ends plymouthd once Hyprland frame is on display.
  # Hyprland without frame after 15 s: ends it anyway, console shows again.
  quitSplash = pkgs.writeShellScript "quit-splash" ''
    ${plymouth} --ping || exit 0
    for _ in $(seq 150); do
      grep -qs 'allocated by = .*Hyprland' /sys/kernel/debug/dri/*/state && break
      sleep 0.1
    done
    ${plymouth} quit --retain-splash
  '';
in
{
  imports = [ ./login-auth.nix ];

  services.displayManager.defaultSession = lib.mkDefault "hyprland-uwsm";

  services.greetd = {
    enable = true;
    settings = {
      default_session.command = toString greeterSession;
      initial_session = lib.mkIf config.services.displayManager.autoLogin.enable {
        user = config.services.displayManager.autoLogin.user;
        command = toString startSession;
      };
    };
  };

  # greetd exits with error when greeter exits without starting a session.
  # Module option restarts on success alone.
  # Autologin runs on first greetd start of a boot alone (runfile /run/greetd.run).
  services.greetd.restart = false;
  systemd.services.greetd.serviceConfig.Restart = "always";

  # Default `idle` waits up to 5 s for other units, to keep boot messages off text greeters.
  systemd.services.greetd.serviceConfig.Type = lib.mkForce "simple";

  # Splash stays until Hyprland replaces it.
  # Stock order ends splash first and leaves display black for seconds.
  services.greetd.greeterManagesPlymouth = splash;
  systemd.services.greetd.after = lib.mkIf splash [ "plymouth-start.service" ];
  systemd.services.greetd.serviceConfig.ExecStartPre = lib.mkIf splash "-${releaseSplash}";

  # Unit of its own: graphical.target waits for ExecStartPost of greetd and for stock plymouth-quit units.
  # uwsm waits for graphical.target before it starts Hyprland of autologin.
  systemd.services.quit-splash = lib.mkIf splash {
    description = "End boot splash once Hyprland draws";
    wantedBy = [ "greetd.service" ];
    after = [ "greetd.service" ];
    serviceConfig.ExecStart = quitSplash;
  };
  systemd.services.plymouth-quit = lib.mkIf splash { wantedBy = lib.mkForce [ ]; };
  systemd.services.plymouth-quit-wait = lib.mkIf splash { wantedBy = lib.mkForce [ ]; };

  # Login session.
  security.loginAuth.services.greetd.startsSession = true;

  # Greeter session: greetd skips auth, runs account and session.
  # pam_systemd registers it with logind, which starts user manager of `greeter` with PipeWire.
  security.pam.services.greetd-greeter.startSession = true;

  environment.systemPackages = [ pkgs.bibata-cursors ];
}
