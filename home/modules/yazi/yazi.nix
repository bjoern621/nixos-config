{ pkgs, ... }:

{
  programs.yazi = {
    enable = true;
    package = pkgs.yazi.override {
      yazi-unwrapped = pkgs.yazi-unwrapped.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          # Selection while typing in input boxes, as zsh line editing has (terminal-editing.zsh).
          # Upstream input only selects in vim visual mode.
          ./input-selection.patch
          # Change directory prompt opens on current dir.
          # Upstream opens it empty for local dirs.
          ./cd-prefill.patch
          # Left and Right move focus between Yes and No in confirm dialogs, Enter submits focused one.
          # Upstream buttons take no focus.
          ./confirm-focus.patch
        ];
      });
    };
    enableZshIntegration = true;
    shellWrapperName = "y";

    plugins.smart-enter = ./smart-enter.yazi;
    initLua = ./init.lua;

    keymap.mgr.prepend_keymap = [
      {
        on = "<Enter>";
        run = "plugin smart-enter";
        desc = "Enter the child directory, or open the file";
      }
      {
        on = "<Backspace>";
        run = "leave";
        desc = "Back to the parent directory";
      }
      {
        on = "<Delete>";
        run = "remove";
        desc = "Trash selected files";
      }
      {
        on = "<C-q>";
        run = "quit";
        desc = "Quit the process";
      }
      {
        on = "<C-c>";
        run = "yank";
        desc = "Yank selected files (copy)";
      }
      {
        on = "<C-x>";
        run = "yank --cut";
        desc = "Yank selected files (cut)";
      }
      {
        on = "<C-v>";
        run = "paste";
        desc = "Paste yanked files";
      }
    ];

    # --focused and focus come from confirm-focus.patch.
    keymap.confirm.prepend_keymap = [
      {
        on = "<Left>";
        run = "focus prev";
        desc = "Focus Yes";
      }
      {
        on = "<Right>";
        run = "focus next";
        desc = "Focus No";
      }
      {
        on = "<Enter>";
        run = "close --focused";
        desc = "Submit the focused button";
      }
    ];

    # GUI-style selection, same keys as zsh (terminal-editing.zsh).
    # --select, and yank/delete while typing, come from input-selection.patch.
    # Typing and pasting replace selection.
    # Backspace and Delete remove it.
    keymap.input.prepend_keymap = [
      {
        on = "<C-a>";
        run = [
          "insert"
          "move bol"
          "move eol --select"
        ];
        desc = "Select all";
      }
      {
        on = "<S-Left>";
        run = "move -1 --select";
        desc = "Select a character back";
      }
      {
        on = "<S-Right>";
        run = "move 1 --select";
        desc = "Select a character forward";
      }
      {
        on = "<S-Home>";
        run = "move bol --select";
        desc = "Select to the BOL";
      }
      {
        on = "<S-End>";
        run = "move eol --select";
        desc = "Select to the EOL";
      }
      {
        on = "<C-S-Left>";
        run = "backward lean --select";
        desc = "Select a word back";
      }
      {
        on = "<C-S-Right>";
        run = "forward lean --end-of-word --select";
        desc = "Select a word forward";
      }
      {
        on = "<C-x>";
        run = "delete --cut";
        desc = "Cut selected characters";
      }
      # kitty passes Ctrl+Shift+C through while yazi runs (terminal.nix).
      {
        on = "<C-C>";
        run = "yank";
        desc = "Copy selected characters";
      }
    ];
  };
}
