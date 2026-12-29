{
  config,
  lib,
  ...
}:

let
  tailnet = import ../../lib/tailnet.nix;
  # The agent needs the server's address to dial it and its own to be dialled back on.
  # Neither exists before this host's first `tailscale up`, and an agent pointed at nothing
  # restarts forever, so k3s waits for both.
  joinable = tailnet.vmk3s != null && tailnet.hetzner-hel1 != null;
in
{
  imports = [
    ./machine.nix
    ./hardware-configuration.nix
    ../../modules/sudo-pwfeedback.nix
    ../../modules/server-base.nix
    ../../modules/kitty-terminfo.nix
    ../../modules/cleanup.nix
    ../../modules/nix-substituter-fallback.nix
    ../../modules/attic-pull-system.nix
    ../../modules/sops.nix
    ../../modules/scripts
    ../../modules/sysconf-checkout.nix
    ../../modules/sysconf-auto-pull.nix
    ../../modules/sysconf-revision.nix
    ../../modules/k3s-tailnet.nix
    ../../modules/k3s-disk-room.nix
    ../../modules/pod-log-age.nix
    ../../modules/k3s-gitlab-registry.nix
    ../../modules/telemetry-agent.nix
    ../../modules/blocklist.nix
  ];

  sysconf.checkout.enable = true;

  services.sysconf-auto-pull = {
    enable = true;
    user = "root";
  };
  services.sysconf-revision.enable = true;

  time.timeZone = "Europe/Berlin";

  # Three job pods at the runner's 3Gi ceiling pass the 8 GiB,
  # and idle pages of a build leave RAM before the kernel kills the pod that holds them.
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 8 * 1024;
    }
  ];

  # Idle pages go out, pages a build is working on stay in. The default of 60 swaps a
  # working set that a CI job is about to read again.
  boot.kernel.sysctl."vm.swappiness" = 20;

  # Third node of the hh cluster, joining the vmk3s server over the tailnet.
  # See docs/k3s-cluster.md for what schedules here and how a workload asks to.
  services.k3s-tailnet.enable = true;
  # Unused images leave while one image build, which writes up to 10 GiB, still fits above the point where the kubelet stops pods.
  # The databases of production write to this disk.
  services.k3s-disk-room = {
    enable = true;
    imagesLeaveAtPercent = 80;
  };

  # Pidgemail promises its users 14 days for logs.
  services.pod-log-age = {
    enable = true;
    namespaces = [ "pidgemail*" ];
  };

  warnings = lib.optional (
    !joinable
  ) "hetzner-hel1: k3s stays off until lib/tailnet.nix records both node addresses.";

  sops.secrets.k3s-agent-token.sopsFile = ../../secrets/k3s-agent.yaml;

  services.k3s = lib.mkIf joinable {
    enable = true;
    role = "agent";
    serverAddr = "https://${tailnet.vmk3s}:6443";
    tokenFile = config.sops.secrets.k3s-agent-token.path;
    extraFlags = [
      # The tailnet address: the rest of the cluster dials this node on it,
      # Cilium tunnels to it, and eth0's public address would put the kubelet on the internet.
      "--node-ip=${tailnet.hetzner-hel1}"

      # Address that Cilium's Node IPAM gives the Gateway hetzner (hh-cluster-infra);
      # without the flag k3s reports the tailnet one.
      # Hetzner keeps the primary IPv4 for the server's lifetime and hands it out over DHCP.
      "--node-external-ip=2.29.45.107"

      # Swap on the host stops the kubelet from starting unless it is told to expect it, so
      # this flag and swapDevices above land in one activation or the node drops out.
      "--kubelet-arg=fail-swap-on=false"

      # The taint is the whole placement policy: nothing runs here that did not ask to.
      # A workload opts in with the matching toleration, and picks this node in particular
      # with nodeSelector on the label. The runner manager does, for its job pods.
      "--node-label=node.hh/site=hetzner"
      "--node-taint=node.hh/site=hetzner:NoSchedule"
    ];

    extraKubeletConfig = {
      failSwapOn = false;

      # The kubelet takes swap away from every container unless it is told otherwise.
      # LimitedSwap lends a burstable pod swap in proportion to the memory it requested,
      # which every job pod is.
      memorySwap.swapBehavior = "LimitedSwap";

      # k3s names disk thresholds alone, which drops the kubelet's default for memory.
      # The node would swap until the kubelet stops answering, and prod with it.
      # A CI job pod goes first, since it runs past its request and ranks below prod (hh-cluster-infra).
      # Soft: a hard threshold shrinks the node's allocatable memory,
      # and a heavy job would leave no room for another one.
      # One heavy job beside two others dips under the threshold for up to a minute.
      evictionSoft."memory.available" = "1300Mi";
      evictionSoftGracePeriod."memory.available" = "2m";
      # s. Without it, the kubelet kills an evicted pod at once.
      evictionMaxPodGracePeriod = 30;
      # Under the threshold and for this long after (k3s: 5m), the node takes no new pod except a DaemonSet's.
      # A prod pod created in that time stays Pending, whatever memory it requests.
      evictionPressureTransitionPeriod = "30s";
    };
  };

  # Host journald is the one signal the in-cluster DaemonSet cannot read.
  # Same shape as the other nodes: forwarded via OTLP into the collector's ClusterIP,
  # so it inherits the full store fan-out rather than naming any store here.
  # hostMetrics stays off because the DaemonSet's hostmetrics already reports this machine.
  services.telemetry-agent = {
    enable = true;
    hostMetrics = false;
  };
  services.blocklist.enable = true;

  # 80 and 443 reach Gateway hetzner through Cilium's datapath ahead of this firewall.
  # Nothing else listens publicly.
}
