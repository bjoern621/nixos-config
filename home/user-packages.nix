{ pkgs, ... }:

{
  home.packages = with pkgs; [
    gimp
    obsidian
    virt-manager # libvirt VM GUI, e.g. homelab host VM management
    kubernetes-helm # helm cmd (Kubernetes package manager)
    ripgrep # rg cmd (fast grep)
    bruno # API client
    dnsutils # dig, nslookup, host
    wlr-randr # xrandr (X11 Resize and Rotate) for wlroots (wayland roots) compositors
    usbutils # lsusb
    brightnessctl # backlight control (used by Hyprland brightness keys)
    tldr # tldr cmd (summary pages)
    t3code # T3 Code, desktop GUI for coding agents (Codex, Claude Code)
  ];
}
