{
  nixosModules.insecure =
    { config, lib, ... }:
    let
      cfg = config.insecure;
    in
    {
      options.insecure.packages = lib.mkOption {
        type = lib.types.listOf lib.types.str;
      };
      config.nixpkgs.config.allowInsecurePredicate = pkg: builtins.elem (lib.getName pkg) cfg.packages;
    };
}
