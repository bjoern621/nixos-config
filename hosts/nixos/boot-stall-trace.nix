{ pkgs, ... }:

# Diagnosis, drop once cause of stall is known.
# About 5 s into every boot, driver loads from vfat (/boot) to amdgpu stall for 4 to 6 s.
# Kernel log then shows only TAS2781 speaker amp loading its firmware.
#
# Records who waits for whom:
#   journalctl -b -k | rg -A30 'Show Blocked State'
#   journalctl -b -k -g 'returned .* after'
{
  boot.kernelParams = [
    # Duration of every driver start.
    "initcall_debug"
    # Duration of every start that runs in background; module loading waits for all of those.
    ''dyndbg="file kernel/async.c +p"''
    "log_buf_len=4M"
  ];

  systemd.services.boot-stall-trace = {
    description = "Log stacks of blocked tasks during boot stall";
    wantedBy = [ "sysinit.target" ];
    unitConfig.DefaultDependencies = false;
    serviceConfig.Type = "simple";
    path = [ pkgs.coreutils ];
    # sysrq w: stack of every task in uninterruptible sleep.
    script = ''
      for _ in 1 2 3 4 5; do
        echo w > /proc/sysrq-trigger
        sleep 1.5
      done
    '';
  };
}
