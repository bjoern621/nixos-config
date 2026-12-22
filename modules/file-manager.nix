{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    gvfs # sftp, smb, trash and network location backends
  ];

  services.gvfs.enable = true;    # needed for trash and network locations in GTK apps and file dialogs
  services.udisks2.enable = true; # needed for removable media and mounting
}
