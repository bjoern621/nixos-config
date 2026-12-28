{ ... }:

# Drivers that udev tries at every boot and that refuse with ENODEV on these machines.
# Kernel cleanup of refused module (codetag_unload_module, kvfree_rcu_barrier) holds slab_mutex
# while it flushes every slab cache on every CPU.
# Modules creating slab cache need that lock, so /boot mount and graphics wait.
{
  boot.blacklistedKernelModules = [
    # Fujitsu Extended Socket network. Matches generic mainboard ID PNP0C02.
    "fjes"
    # AMD MI300A accelerators.
    "fmpm"
    # ECC memory errors. Drop with ECC modules installed.
    "amd64_edac"
    # Refuses while amd_pstate runs. Drop with amd_pstate=disable.
    "acpi_cpufreq"
  ];
}
