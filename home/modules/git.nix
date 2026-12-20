{ pkgs, lib, ... }:

let
  # Agent worktrees and personal agent notes stay out of every repository.
  agentFiles = [
    "**/.claude/settings.local.json"
    "**/.claude/worktrees/"
    "**/CLAUDE.md"
    "**/CLAUDE.local.md"
  ];
in
{
  # https://nixos.wiki/wiki/Git

  home.packages = with pkgs; [
    git
    git-credential-manager
    git-crypt # nixos-config icons; key in ~/.config/git-crypt/
  ];

  programs.git = {
    enable = true;

    settings = {
      user = {
        name = "Björn";
        email = "41452212+bjoern621@users.noreply.github.com";
      };
      init.defaultBranch = "main";

      pull.rebase = true; # Rebases local commits on top of the remote. Linear history, no merge commits.
      rebase.autoStash = true; # makes rebase-pulls stash dirty files, pull, then unstash. Removes the clean-tree requirement (git pull --rebase doesn't work if there are uncommitted changes), at the cost of occasional stash-pop conflicts.

      # Configure git-credential-helper with libsecret
      # Allows storing the git password and not needing to retype it over and over again
      # https://github.com/NixOS/nixpkgs/pull/236850#issuecomment-2398121923
      credential.helper = "${pkgs.git-credential-manager}/bin/git-credential-manager";

      # Use secretservice credential store with GCM
      # Works with e.g. gnome-keyring
      credential.credentialStore = "secretservice";

      # GCM opens account picker once keyring holds second github.com login,
      # e.g. `x-access-token` from token-in-URL clone.
      # Pinned name skips picker.
      credential."https://github.com".username = "bjoern621";

      # `git nuke` resets the repository to its last commit.
      # It undoes edits and deletes untracked and ignored files such as `target/`.
      # Each -e keeps one agent file that -x would delete.
      alias.nuke =
        "!git reset --hard && git clean -fdx "
        + lib.concatMapStringsSep " " (f: "-e ${lib.escapeShellArg f}") agentFiles;
    };

    ignores = agentFiles;

    # Author email per forge.
    # No per-repo setup on clone.
    includes =
      let
        # Registered account address.
        # GitLab's private-address hostname names the old tailnet,
        # so a private address links to no account.
        gitlab.user.email = "bjoern@bjoernblessin.de";
        # `**` spans slashes only as whole path component,
        # so scp form needs `*` for namespace segment.
        urlForms = host: [
          "https://${host}/**"
          "ssh://git@${host}/**"
          "git@${host}:*/**"
        ];
        # Both names reach the same instance.
        hosts = [
          "gitlab.bjoernblessin.de"
          "gitlab.tail598964.ts.net"
        ];
      in
      map (url: {
        condition = "hasconfig:remote.*.url:${url}";
        contents = gitlab;
      }) (lib.concatMap urlForms hosts);
  };
}
