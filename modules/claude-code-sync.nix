# Syncs Claude Code state that Claude edits itself across every laptop importing this module:
# global CLAUDE.md, settings.json, loose skills, auto memory and each repo's untracked CLAUDE.md.
# home/modules/claude-code.nix installs Claude Code and patches settings.json and ~/.claude.json.
# Split, since Syncthing setup sits at system level (syncthing-relay.nix).
#
# Memory folder names carry project path, so memory matches only where repos sit at same path.
# Running session keeps CLAUDE.md it loaded at start.
# Same file edited on two laptops between syncs: older edit becomes .sync-conflict-* copy.
# Relay keeps 30 days of replaced versions.
#
# Negated pattern below folder root makes Syncthing walk and watch every ignored dir.
# Dirs ignored before first negation get skipped.

{
  imports = [ ./syncthing-relay.nix ];

  home-manager.users.bjoern.services.syncthing.settings.folders = {
    claude-config = {
      path = "~/.claude";
      devices = [ "relay" ];
      # Default 10 s delays every sync after save.
      fsWatcherDelayS = 1;
      ignorePatterns = [
        # Heavy dirs: jobs alone holds 160k dirs.
        # New heavy top-level dir belongs here.
        "/jobs"
        "/plugins"
        "/session-env"
        "/file-history"
        # claude.ai account syncs these.
        "/skills/synced"
        "/skills/.trash"
        "!/CLAUDE.md"
        "!/settings.json"
        "!/skills"
        "!/projects/*/memory"
        # Transcripts, credentials, caches stay per laptop.
        "*"
      ];
    };

    claude-projects = {
      path = "~/git";
      devices = [ "relay" ];
      fsWatcherDelayS = 1;
      ignorePatterns = [
        # Walk and watch stop at depth 3: ~/git holds 300k dirs.
        # Also keeps worktree copies under .claude/worktrees out.
        "/*/*/*/*"
        "!/*/CLAUDE.md"
        "!/*/CLAUDE.local.md"
        # Repos nested in a product dir, such as pidgemail/client.
        "!/*/*/CLAUDE.md"
        "!/*/*/CLAUDE.local.md"
        "*"
      ];
    };
  };
}
