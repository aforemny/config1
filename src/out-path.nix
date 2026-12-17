{ lib, ... }:
{
  options._outPath = lib.mkOption {
    type = lib.types.path;
  };
  options._configurationRevision = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
  };
}
