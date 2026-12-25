# Raspberry Pi SD card hosts

This guide installs a Raspberry Pi host, such as `pi-4b-hh` or `pi-3b-bu`, from a pre-built SD card image.

- The image comes from the host's flake and boots directly into the configured system.
- The first system always goes onto the card at home.
  A remote install that fails leaves the Pi unreachable, since it has no rescue console.
- A Pi bound for another LAN gets its whole setup at home.
  After the move, you log in over the tailnet, and the Pi pulls its updates from GitHub every day.

## What you need

- A Raspberry Pi 3B, 3B+ or 4.
  The print on the board names the model.
- An SD card of 32 GB or more, since the host keeps two weeks of system generations.
- An Ethernet cable to the router for the first boot.
- A build machine that emulates aarch64.
  The `nixos` host sets `boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` for this.

> [!NOTE]
> A USB stick replaces the card on a 3B+ and a 4.
> A plain 3B needs a one-time fuse setting before it boots from USB.
> An SD card works right away.

## Build the image

Build on the machine with the repository checked out:

```bash
nix build ~/git/nixos-config/hosts/<host>#sdImage
```

The compressed image lands at `result/sd-image/*.img.zst`.

## Flash the card

> [!CAUTION]
> `dd` overwrites the device that you name, without asking.
> Compare the size and model in the `lsblk` output with your card first.

```bash
lsblk -o NAME,SIZE,TRAN,MODEL
zstdcat result/sd-image/*.img.zst | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

To use Raspberry Pi Imager instead, unpack the image and pick the file under **Use custom**:

```bash
zstdcat result/sd-image/*.img.zst > /tmp/<host>.img
```

## First boot

1. Insert the card, connect Ethernet and power on the Pi.
   The first boot takes a few minutes, since the Pi grows its partition to the size of the card.
2. Log in from a machine that holds an admin SSH key:

    ```bash
    ssh ops@<host>.fritz.box
    ```

3. Change the initial `ops` password from `1234`:

    ```bash
    passwd
    ```

   SSH accepts admin keys only, so this password change does not enable SSH password login.
   The password is still used for local console login and sudo. Change it before joining the tailnet.

4. Check that the first boot cloned the repository, which needs internet access:

    ```bash
    systemctl status sysconf-checkout
    ```

5. Generate the hardware configuration:

    ```bash
    sudo nixos-generate-config --show-hardware-config | sudo tee /etc/nixos/hardware-configuration.nix
    ```

    [Hardware configuration](../README.md#hardware-configuration) explains where this file goes.

6. Pull and rebuild once, which proves that the daily update works:

    ```bash
    sysconf-pull
    ```

## Join the tailnet

1. Pick the tags of the host:

    | Tag | Needed for |
    | --- | --- |
    | `tag:remote-host` | SSH over the tailnet, for a host on another LAN |

2. Log in with those tags and open the printed link as a tailnet admin:

    ```bash
    sudo tailscale up --advertise-tags=tag:remote-host
    ```

3. Check in the [admin console](https://login.tailscale.com/admin/machines) that the host shows its tags and "Expiry disabled".
   A host whose key expires drops off the tailnet.

## Move the Pi to another LAN

1. For a place without a cable, store its Wi-Fi while the Pi is still at home:

    ```bash
    sudo nmcli connection add type wifi con-name <name> ssid <ssid> wifi-sec.key-mgmt wpa-psk wifi-sec.psk <password>
    ```

2. Reboot the Pi, then log in over the tailnet:

    ```bash
    ssh ops@<host>.tail598964.ts.net
    ```

    Move the Pi only once this login works.

3. Shut the Pi down with `sudo poweroff` before you pull the plug, since a power cut can damage the card.
4. Connect it at the new place.
   It takes an address from DHCP and needs no port forwarded on that router.
