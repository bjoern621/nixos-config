{ config, pkgs, ... }:

let
  # xdph runs picker synchronously and reads `[SELECTION]<flags>/<source>` from stdout.
  # Output without `[SELECTION]` cancels the share.
  # Picker UI lives in running Quickshell (windows/SharePicker.qml), reached over IPC.
  # Quickshell answers one line into FIFO.
  sharePicker = pkgs.writeShellApplication {
    name = "quickshell-share-picker";
    runtimeInputs = [
      config.quickshell.package
      pkgs.coreutils
      pkgs.slurp
    ];
    text = ''
      allow_token=false
      for arg in "$@"; do
        if [ "$arg" = "--allow-token" ]; then allow_token=true; fi
      done

      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      mkfifo "$dir/reply"

      # Shell down: no output, share cancelled.
      qs ipc call sharePicker open "$dir/reply" "''${XDPH_WINDOW_SHARING_LIST:-}" "$allow_token" > /dev/null || exit 0

      # Timeout covers Quickshell dying without reply.
      reply=$(timeout 600 head -n1 "$dir/reply") || exit 0
      [ -n "$reply" ] || exit 0

      flags=''${reply%%/*}
      sel=''${reply#*/}
      # Region drawn after picker unmapped.
      # slurp must see bare screen.
      if [ "$sel" = region ]; then
        sel="region:$(slurp -f '%o@%X,%Y,%W,%H')" || exit 0
      fi
      printf '[SELECTION]%s/%s\n' "$flags" "$sel"
    '';
  };
in
{
  xdg.configFile."hypr/xdph.conf".text = ''
    screencopy {
      custom_picker_binary = ${sharePicker}/bin/quickshell-share-picker
    }
  '';

  wayland.windowManager.hyprland.extraLuaFiles."screen-share-picker".content = ./screen-share-picker.lua;
}
