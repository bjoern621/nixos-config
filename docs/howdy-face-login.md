# Howdy Face Login

Face recognition for login screen and session lock via [Howdy](https://github.com/boltgolt/howdy).
Module config: [modules/howdy.nix](../modules/howdy.nix). PAM wiring:
[modules/login-auth.nix](../modules/login-auth.nix).

## First-Time Setup

### 1. Calibrate the IR emitter

The IR LED sits on its own USB device and turns on only after a UVC control packet.
`linux-enable-ir-emitter`, enabled in [modules/howdy.nix](../modules/howdy.nix), replays the saved packet on each boot.
Finding the packet takes one interactive run:

```sh
sudo -E linux-enable-ir-emitter configure -m
```

The tool cycles through candidate packets and asks whether the LED lit up
during each test. The IR LED is invisible to the naked eye but shows as a
violet glow through a phone camera. Point a phone at the laptop's camera
bezel during each test and answer `y` for the packet that lit it.

### 2. Enroll a face

```sh
sudo howdy -U bjoern add
```

Sit at typical laptop distance under normal lighting. Re-run for additional
models (different lighting, glasses on/off); matching checks against all
enrolled encodings.

### 3. Test

Lock the session with `loginctl lock-session` and click the face icon at
the lock screen prompt without typing anything. The session unlocks within ~1s
under good lighting.
