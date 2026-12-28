{ config, ... }:

# Splash without black gap on AMD graphics.
# Plymouth waits DeviceTimeout (8 s) for real display driver, then draws on firmware framebuffer.
# amdgpu loaded from root disk arrives after that and blanks display mid-splash.
# From initrd it arrives before first splash frame.
#
# Costs ~40 MB of /boot per initrd (firmware of every amdgpu chip).
# Text-only rescue entry goes without.
{
  hardware.amdgpu.initrd.enable = config.boot.plymouth.enable;
}
