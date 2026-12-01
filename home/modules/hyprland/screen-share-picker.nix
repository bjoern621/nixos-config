{ pkgs, ... }:

{
  xdg.configFile."hypr/xdph.conf".text = ''
    screencopy {
      custom_picker_binary = ${pkgs.hyprland-preview-share-picker}/bin/hyprland-preview-share-picker
    }
  '';

  xdg.configFile."hyprland-preview-share-picker/config.yaml".text = ''
    stylesheets: [ "${./screen-share-picker.css}" ]
    default_page: outputs
    outputs:
      show_label: true
    region:
      command: ${pkgs.slurp}/bin/slurp -f '%o@%X,%Y,%W,%H'
  '';
}
