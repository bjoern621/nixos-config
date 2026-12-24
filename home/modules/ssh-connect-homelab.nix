{ ... }:

{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    extraConfig = ''
      Include ~/.ssh/config.local
    '';
    # `matchBlocks` is deprecated; `settings` uses upstream OpenSSH directive
    # names. The "*" block is always emitted last as the default host config.
    settings = {
      "*" = {
        AddKeysToAgent = "no";
        # `SetEnv` delivers TERM without the server accepting it, unlike every
        # other variable.
        # A host outside this repo carries no `xterm-kitty` terminfo and takes
        # this fallback, which every ncurses build ships.
        # Repo hosts import `modules/kitty-terminfo.nix` and override per host.
        SetEnv.TERM = "xterm-256color";
        Compression = false;
        ForwardAgent = false;
        HashKnownHosts = true;
        ServerAliveCountMax = 3;
        ServerAliveInterval = 0;
      };

      # FritzBox DNS names.
      # Bare name: resolved orders search domains per link,
      # and MagicDNS answer lands on tailnet IP where ACL keeps 22 closed.
      # mDNS name: multicast stops at LAN, so wireguard tunnel resolves nothing.
      homelab = {
        SetEnv.TERM = "xterm-kitty";
        HostName = "homelab.fritz.box";
        User = "ops";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };

      vmk3s = {
        SetEnv.TERM = "xterm-kitty";
        HostName = "vmk3s.fritz.box";
        User = "ops";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };

      pi-4b-hh = {
        SetEnv.TERM = "xterm-kitty";
        HostName = "pi-4b-hh.fritz.box";
        User = "ops";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };

      # Sits on another LAN, so tailnet is only path.
      # tag:remote-host opens 22 (tailscale/policy.hujson in hh-cluster-infra).
      pi-3b-bu = {
        SetEnv.TERM = "xterm-kitty";
        HostName = "pi-3b-bu.tail598964.ts.net";
        User = "ops";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };

      vm112 = {
        HostName = "vm112.kss.ful.inf.haw-hamburg.de";
        User = "padawan";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };

      # netcup VPS. Reached by rDNS name, not by address: the name is what SCP
      # keeps pointing at the machine.
      # root, because `nixos-rebuild --target-host` activates as root and the host
      # declares no other account.
      netcup-g12 = {
        SetEnv.TERM = "xterm-kitty";
        HostName = "v2202608396017497611.powersrv.de";
        User = "root";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };

      # Hetzner CX33 in Helsinki, carrying CI jobs for the k3s cluster.
      # root, because the cloud image declares no other account.
      hetzner-hel1 = {
        HostName = "2.29.45.107";
        User = "root";
        IdentityFile = "/home/bjoern/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };
    };
  };
}
