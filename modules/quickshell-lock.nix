{ ... }:

{
  imports = [ ./login-auth.nix ];

  # PAM service of Quickshell session lock (LockContext.qml, PamContext config "quickshell-lock").
  # Lock runs in user's Quickshell process.
  # Stack authenticates as that user.
  security.loginAuth.services.quickshell-lock = { };
}
