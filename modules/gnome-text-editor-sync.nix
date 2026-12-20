# Syncs GNOME Text Editor state (open tabs, unsaved drafts) across every laptop importing this module.
#
# Editor reads drafts at start alone and writes session at close.
# Close editor before switching laptops.
# Editor open on two laptops at once: last close wins, new tabs of the other one lost.

{
  imports = [ ./syncthing-relay.nix ];

  home-manager.users.bjoern.services.syncthing.settings.folders.gnome-text-editor = {
    path = "~/.local/share/org.gnome.TextEditor";
    devices = [ "relay" ];
    # Default 10 s delays every sync after save.
    fsWatcherDelayS = 1;
    # Recent-files list changes on every open.
    # Skipped to avoid conflict copies.
    ignorePatterns = [ "recently-used.xbel" ];
  };
}
