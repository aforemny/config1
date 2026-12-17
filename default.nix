{
  lib ? import "${sources.nixpkgs}/lib",
  sources ? import ./npins,
  system ? builtins.currentSystem,
  # The commit this tree was built from (KONF.2.5, src/dos.nix); git's view
  # of the checkout, "<rev>-dirty" with uncommitted changes.
  configurationRevision ?
    if builtins.pathExists ./.git then
      let
        git = builtins.fetchGit ./.;
      in
      git.dirtyRev or git.rev
    else
      null,
}:
let
  specialArgs = {
    inherit sources system;
  };
  eval = lib.evalModules {
    modules = [
      {
        _agenix-rekey = {
          masterIdentities = [
            {
              identity = "~/.ssh/id_ed25519";
              pubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBvRliydgYlyjKeMAEuVWWvmr82rZBXaA5ZM9U8r0pyN";
            }
          ];
          secretsDir = toString ./. + "/secrets";
        };
        _outPath = ./.;
        _configurationRevision = configurationRevision;
      }
    ]
    ++ lib.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive (toString ./. + "/src"));
    inherit specialArgs;
  };
in
eval
// specialArgs
// {
  inherit (eval._module.args) pkgs;
  inherit (eval._module.args.pkgs) lib;
}
