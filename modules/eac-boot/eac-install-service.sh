# Installs EAC service from setup binary game drops into /tmp.
# Game's own install runs pkexec on pty nobody types into, fails with `pkexec auth failed`.
# Args: <product id>, Fortnite: prod-fn
productId=${1:?Usage: sudo eac-install-service <product id>, Fortnite: prod-fn}
uid=${SUDO_UID:?Run with sudo, the invoking user gets authorized}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Start the game and answer Yes to the Easy Anti-Cheat install prompt."

# Setup lives a few seconds before game deletes it.
while :; do
  for setup in /tmp/EasyAntiCheat_EOS_Setup.*/EasyAntiCheat_EOS_Setup; do
    # Root runs it, so only accept invoking user's file.
    if [ -f "$setup" ] && [ "$(stat -c %u "$setup")" = "$uid" ]; then
      # Copy once game finished writing it.
      size=-1
      while [ "$size" != "$(stat -c %s "$setup")" ]; do
        size=$(stat -c %s "$setup")
        sleep 0.2
      done
      cp "$setup" "$work/EasyAntiCheat_EOS_Setup"
      break 2
    fi
  done
  sleep 0.02
done

chmod 700 "$work/EasyAntiCheat_EOS_Setup"
"$work/EasyAntiCheat_EOS_Setup" install "$productId" --uid="$uid"
echo "Installed. Close the error in the game and start it again."
