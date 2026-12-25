{ sources, ... }:
{
  nixosModules.comma =
    { ... }:
    {
      # `comma` runs a program straight from nixpkgs without installing it:
      # typing `, <name>` (e.g. `, cowsay`) runs `nix-shell -p <name> --run <name>`.
      # It maps the typed command to a package via `nix-locate`, so it needs a
      # nix-index database. nix-index-database ships a prebuilt one (from the
      # `nix-index-database` pin; `npins update nix-index-database` refreshes
      # it) and wraps comma and nix-index to use it, so no per-user `nix-index`
      # run is needed.
      imports = [ "${sources.nix-index-database}/nixos-module.nix" ];

      programs.nix-index-database.comma.enable = true;

      # comma only needs the database, not the command-not-found shell hook, so
      # leave the shell integrations off.
      programs.nix-index = {
        enable = true;
        enableBashIntegration = false;
        enableZshIntegration = false;
        enableFishIntegration = false;
      };
    };
}
