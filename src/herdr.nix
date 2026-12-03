{
  # Herdr, a terminal multiplexer for coding agents (https://herdr.dev), and
  # herdr-core (`hc`), its backend for persistent terminal and agent sessions.
  # Its Claude Code hooks live in the persisted ~/.claude; install them once
  # with `herdr integration install claude`.
  homeManagerModules.herdr =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    lib.mkIf (osConfig.tags.workstation or false) {
      home.packages = [ pkgs.herdr-core ];
      programs.herdr = {
        enable = true;
        settings.onboarding = false;
      };
      # Sessions, so they survive the rootfs rollback.
      state.directories = [ ".local/state/herdr" ];
    };
}
