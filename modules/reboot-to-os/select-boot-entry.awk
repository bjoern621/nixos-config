# Prints boot number of first firmware entry whose label equals `label`.
# Input: `efibootmgr` output, `Boot0003* <label>\t<device path>`.
# Inactive entries carry space in place of `*`.
match($0, /^Boot[0-9A-Fa-f]{4}[* ] /) {
    rest = substr($0, RLENGTH + 1)
    split(rest, field, "\t")
    sub(/ +$/, "", field[1])
    if (field[1] == label) {
        print substr($0, 5, 4)
        exit
    }
}
