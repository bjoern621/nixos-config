# Fancy Boot

Silent boot behind a Plymouth splash showing ccpenguin, the ancestor of Tux, above a thin rounded progress bar.

The `ccpenguin` theme runs on Plymouth's `script` plugin.
`ccpenguin/ccpenguin.script` draws the picture, the bar and the gap between them at the same pixel sizes on every display, centered horizontally, with the picture's top at a fixed fraction of the display height.
`plymouth.force-scale=1` on the kernel command line keeps Plymouth from doubling everything on the laptop panel.
The bar fills during boot.
`modules/display-manager.nix` fills the bar once the login screen starts and keeps the splash until Hyprland shows its first frame.
During shutdown and reboot, a short pill slides back and forth in it, since Plymouth reports no progress there.

Plymouth waits a few seconds for the graphics driver and then starts on the firmware's basic display.
A driver loaded after that takes the display over and turns the screen black for a moment.
`boot.earlyDisplayDriver` names the driver to load before the root disk mounts, which keeps the splash on screen.
Each host sets it to the driver of the card that its desktop draws on.

A LUKS passphrase prompt appears below the bar, one `*` per typed character.

The bar images come from ImageMagick at build time, in `ccpenguin-theme.nix`.

## Picture

`ccpenguin/watermark.png` comes from [File:Ccpenguin, the ancestor of Tux.jpg](https://en.wikipedia.org/wiki/File:Ccpenguin,_the_ancestor_of_Tux.jpg) on the English Wikipedia, which hosts it as a non-free file under fair use.
The file measures 288 px tall.
The script scales it to 403 px.

## Session output

greetd connects the output of the greeter and of the login session to the text console behind the splash.
Both sessions write to the journal, since that console shows between two graphical programs:

```
journalctl -b -t greeter-session -t login-session
```

The `rescue` boot entry prints every kernel and systemd message as text.

## Preview

From a text console (Ctrl+Alt+F3), since Plymouth needs the display the compositor holds:

```
sudo plymouthd
sudo plymouth show-splash
sleep 5
sudo plymouth quit
```
