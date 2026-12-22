{ lib, ... }:

{
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # yazi.desktop from yazi.nix opens folder in kitty.
      "inode/directory" = "yazi.desktop";
      "x-directory/normal" = "yazi.desktop";
    };
  };

  xdg.configFile."gtk-3.0/bookmarks".text = ''
    file:///home/bjoern/Downloads
    file:///home/bjoern/git
  '';

  home.activation.createDownloads = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/Downloads"
  '';
}
