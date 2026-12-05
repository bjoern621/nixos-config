# Copies EAC specialisation and CachyOS-signed systemd-boot onto ESP.
# Adds firmware entry if missing, outside BootOrder.
# Args: <eac toplevel> <signed systemd-boot> <ESP mount> <loader entry file> <firmware label> <select-boot-entry.awk>
eac=$1
loader=$2
esp=$3
entry=$4
label=$5
selectEntry=$6

dir=EFI/eac
mkdir -p "$esp/$dir" "$esp/loader/entries"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Writes via rename so a power cut leaves old or new file whole.
installIfChanged() {
  if ! cmp -s "$1" "$2"; then
    cp "$1" "$2.tmp"
    sync "$2.tmp"
    mv "$2.tmp" "$2"
    echo "updated $2"
  fi
}

installIfChanged "$loader" "$esp/$dir/systemd-bootx64.efi"
installIfChanged "$eac/kernel" "$esp/$dir/linux"

cp "$eac/initrd" "$work/initrd"
chmod u+w "$work/initrd"
if [ -e "$eac/append-initrd-secrets" ]; then
  "$eac/append-initrd-secrets" "$work/initrd"
fi
installIfChanged "$work/initrd" "$esp/$dir/initrd"

# sort-key places entry after lanzaboote's ("lanza") in either loader's menu.
cat >"$work/entry" <<EOF
title NixOS EAC (Fortnite)
sort-key zz-eac
linux /$dir/linux
initrd /$dir/initrd
options init=$eac/init $(cat "$eac/kernel-params")
EOF
installIfChanged "$work/entry" "$esp/loader/entries/$entry"

if [ -z "$(efibootmgr | awk -v label="$label" -f "$selectEntry")" ]; then
  partition=$(findmnt -no SOURCE "$esp")
  disk=/dev/$(lsblk -no PKNAME "$partition")
  number=$(cat "/sys/class/block/$(basename "$partition")/partition")
  efibootmgr --quiet --create-only --disk "$disk" --part "$number" --label "$label" --loader '\EFI\eac\systemd-bootx64.efi'
  echo "created firmware entry \"$label\""
fi
