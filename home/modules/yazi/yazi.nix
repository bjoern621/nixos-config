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
          # Mouse events report Ctrl, Shift and Alt to Lua, for Ctrl+click in init.lua.
          # Upstream Lua sees only the button.
          ./mouse-modifiers.patch
        ];
      });
    };
    enableZshIntegration = true;
    shellWrapperName = "y";

    plugins.smart-enter = ./smart-enter.yazi;
    plugins.shift-select = ./shift-select.yazi;
    plugins.folder-sort = ./folder-sort.yazi;
    # Name clipboard belongs to yazi's built-in plugin, which only pastes.
    plugins.system-clipboard = pkgs.yaziPlugins.clipboard;
    initLua = ./init.lua;

    keymap.mgr.prepend_keymap = [
      {
        on = "<S-Up>";
        run = "plugin shift-select prev";
        desc = "Select files upward";
      }
      {
        on = "<S-Down>";
        run = "plugin shift-select next";
        desc = "Select files downward";
      }
      # Plain arrows clear selection, as in GUI file managers.
      {
        on = "<Up>";
        run = [
          "escape --visual --select"
          "arrow prev"
        ];
        desc = "Previous file";
      }
      {
        on = "<Down>";
        run = [
          "escape --visual --select"
          "arrow next"
        ];
        desc = "Next file";
      }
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
        on = "<F2>";
        run = "rename --cursor=before_ext";
        desc = "Rename selected file(s)";
      }
      {
        on = "<C-c>";
        # yank alone stays inside yazi.
        # Plugin offers yanked files to other apps as text/uri-list, via wl-copy.
        run = [
          "yank"
          "plugin system-clipboard -- --action=copy"
        ];
        desc = "Copy selected files, also for other apps";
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

  # Replaces packaged yazi.desktop, whose Terminal=true leaves picking terminal to each launcher.
  # Folder default in file-manager.nix points here.
  xdg.desktopEntries.yazi = {
    name = "Yazi";
    genericName = "File Manager";
    exec = "kitty yazi %f";
    icon = "yazi";
    type = "Application";
    mimeType = [ "inode/directory" ];
    categories = [
      "System"
      "FileManager"
    ];
  };
}
