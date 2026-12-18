{
  config,
  lib,
  pkgs,
  ...
}:

# PAM stacks for password, face and passkey login.
# greetd login (modules/display-manager.nix) and Quickshell session lock (modules/quickshell-lock.nix) declare one service each.
# Both screens send same responses through home/modules/quickshell/config/lock/AuthContext.qml.

let
  cfg = config.security.loginAuth;

  # Exits 0 on empty authtok (face attempt), 1 otherwise.
  # pam_exec expose_authtok pipes authtok to stdin.
  # IFS= stops read trimming whitespace.
  # All-blank password counts as password.
  isPasswordEmpty = pkgs.writeShellScript "login-is-password-empty" ''
    IFS= read -r password
    [ -z "$password" ]
  '';

  # Exits 0 when authtok equals passkey sentinel (AuthContext.qml passkeySentinel), 1 otherwise.
  # Routes passkey attempt to pam_u2f.
  # Token is no secret and authenticates nothing alone: key still gates.
  isPasskeyToken = pkgs.writeShellScript "login-is-passkey-token" ''
    IFS= read -r token
    [ "$token" = "__fido2_passkey__" ]
  '';

  # Session helper: unlocks GNOME Keyring after face or passkey login by decrypting login password from TPM.
  # Logs under journal tag `login-keyring-tpm`.
  # Setup: docs/keyring-auto-unlock.md.
  unlockKeyringTpm = pkgs.writeShellScript "login-unlock-keyring-tpm" ''
    TAG=login-keyring-tpm
    log() { ${pkgs.util-linux}/bin/logger -t "$TAG" -- "$1"; }
    fail() { log "FAIL: $1"; exit 0; }  # exit 0: never block login

    # Path keeps `sddm` name of earlier display manager: sealed files of existing setups live there.
    TPM_DIR="''${XDG_DATA_HOME:-$HOME/.local/share}/sddm/keyring-tpm"
    if [ ! -d "$TPM_DIR" ]; then
      fail "$TPM_DIR missing. See docs/keyring-auto-unlock.md to seal login password into TPM."
    fi
    for f in password.enc key.pub key.priv; do
      [ -f "$TPM_DIR/$f" ] || fail "$TPM_DIR/$f missing. Re-run setup (docs/keyring-auto-unlock.md)."
    done

    TMP=$(mktemp -d) || fail "mktemp failed"
    trap 'rm -rf "$TMP"' EXIT

    if ! ${pkgs.tpm2-tools}/bin/tpm2_createprimary -Q -c "$TMP/primary.ctx" 2>"$TMP/err"; then
      fail "tpm2_createprimary: $(cat "$TMP/err"). Check tss group membership and /dev/tpmrm0 access."
    fi
    if ! ${pkgs.tpm2-tools}/bin/tpm2_load -Q -C "$TMP/primary.ctx" \
        -u "$TPM_DIR/key.pub" -r "$TPM_DIR/key.priv" -c "$TMP/key.ctx" 2>"$TMP/err"; then
      fail "tpm2_load: $(cat "$TMP/err"). Key files may be from a different TPM/primary; re-seal."
    fi
    if ! ${pkgs.tpm2-tools}/bin/tpm2_encryptdecrypt -Qd -c "$TMP/key.ctx" \
        -o "$TMP/password.txt" "$TPM_DIR/password.enc" 2>"$TMP/err"; then
      fail "tpm2_encryptdecrypt: $(cat "$TMP/err")."
    fi

    # pam_exec runs script as root.
    # gnome-keyring would abort there with "failed dropping capabilities -9".
    # runuser drops to PAM_USER and zeroes caps.
    [ -n "$PAM_USER" ] || fail "PAM_USER not set."
    # --unlock never contacts running daemon.
    # It starts own one.
    # pam_gnome_keyring already started one in this session.
    # Two daemons on same keyring files reload each other's writes,
    # leaving phantom collections that break libsecret clients (git-credential-manager).
    # --replace hands control socket and D-Bus name to new daemon.
    if ! ${pkgs.util-linux}/bin/runuser -u "$PAM_USER" -- \
        ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon --replace --unlock < "$TMP/password.txt" >"$TMP/out" 2>&1; then
      fail "gnome-keyring-daemon --replace --unlock: $(cat "$TMP/out"). Stored password may not match current login password; re-seal after password change."
    fi
    log "OK: keyring unlocked via TPM-sealed password"
  '';

  pamUnix = "${pkgs.linux-pam}/lib/security/pam_unix.so";
  pamExec = "${pkgs.linux-pam}/lib/security/pam_exec.so";
  pamPermit = "${pkgs.linux-pam}/lib/security/pam_permit.so";
  pamEnv = "${pkgs.linux-pam}/lib/security/pam_env.so";

  # Read by pam_env before pam_systemd registers session.
  # greetd passes no session type for autologin (initial_session).
  # logind would record tty without it.
  waylandSessionEnv = pkgs.writeText "login-wayland-session-env" ''
    XDG_SESSION_TYPE DEFAULT=wayland
  '';
  pamGnomeKeyring = "${pkgs.gnome-keyring}/lib/security/pam_gnome_keyring.so";
  pamU2f = "${pkgs.pam_u2f}/lib/security/pam_u2f.so";
  u2fAuthfile = config.security.pam.u2f.settings.authfile;
  # Without howdy, face path skips onto pam_unix backstop and fails.
  howdyAuthRule = lib.optionalString config.services.howdy.enable "auth  [success=done default=ignore]  ${config.services.howdy.package}/lib/security/pam_howdy.so";

  # Response picks one of three separate paths.
  # No method adds second factor to another:
  #   passkey button (sentinel)    -> pam_u2f alone. Touch -> done. Any failure dies without falling through to face.
  #   face button, empty submit    -> Howdy alone.
  #   typed password               -> pam_unix alone.
  #
  # Rule walk (auth):
  #   pam_unix optional         - prompts once, captures authtok for later rules. Result discarded.
  #   pam_exec isPasskeyToken   - sentinel: success skips to pam_u2f.
  #   pam_exec isPasswordEmpty  - empty: success skips to Howdy.
  #   pam_gnome_keyring         - login session alone: unlocks keyring with typed password.
  #   pam_unix try_first_pass   - password path: reuses captured authtok. Correct -> done. Wrong -> die.
  #   pam_u2f                   - passkey path.
  #   pam_howdy                 - face path: success -> done. Failure -> ignore.
  #   pam_unix required         - face/password backstop. Rejects empty authtok against real hash.
  #                               pam_setcred() calls it for initgroups credentials:
  #                               howdy and pam_exec return PAM_CRED_INSUFFICIENT from setcred.
  #
  # nullok sits on first rule alone, whose result is discarded.
  # pam_unix consults nullok solely when stored hash is empty.
  # On enforcing rule it turns "deny" into "log in with no authentication".
  # Backstop gets empty authtok without nullok: try_first_pass consumes non-NULL empty string from first rule without re-prompting.
  authRules =
    startsSession:
    let
      # Classifier success skips the rest of the classifiers and the typed-password rule.
      skip = toString (if startsSession then 3 else 2);
    in
    ''
      auth  optional                    ${pamUnix} likeauth nullok
      auth  [success=${skip} default=ignore]  ${pamExec} quiet expose_authtok ${isPasskeyToken}
      auth  [success=${skip} default=ignore]  ${pamExec} quiet expose_authtok ${isPasswordEmpty}
    ''
    + lib.optionalString startsSession ''
      auth  optional                    ${pamGnomeKeyring}
    ''
    + ''
      auth  [success=done default=die]  ${pamUnix} try_first_pass
      auth  [success=done default=die]  ${pamU2f} authfile=${u2fAuthfile} cue
      ${howdyAuthRule}
      auth  required                   ${pamUnix} try_first_pass
    '';

  # Session lock drives auth phase alone.
  # Account rule keeps file valid.
  sessionRules =
    startsSession:
    if startsSession then
      ''
        account   include   login
        password  substack  login
        session   required  ${pamEnv} conffile=${waylandSessionEnv} readenv=0
        session   include   login
        session   optional  ${pamExec} seteuid quiet ${unlockKeyringTpm}
      ''
    else
      ''
        account  required  ${pamPermit}
      '';
in
{
  options.security.loginAuth.services = lib.mkOption {
    description = "PAM services that take password, face and passkey through one stack.";
    default = { };
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.startsSession = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Opens Wayland login session: unlocks GNOME Keyring, runs login account and session rules.";
        };
      }
    );
  };

  config = lib.mkIf (cfg.services != { }) {
    security.pam.services = lib.mapAttrs (_: service: {
      text = lib.mkForce (authRules service.startsSession + "\n" + sessionRules service.startsSession);
    }) cfg.services;

    # `tss` group + udev rules for /dev/tpmrm0 access (TPM keyring unlock).
    security.tpm2.enable = true;
    users.users.bjoern.extraGroups = [ "tss" ];
    environment.systemPackages = [ pkgs.tpm2-tools ];
  };
}
