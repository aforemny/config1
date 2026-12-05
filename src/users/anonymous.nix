{ config, sources, ... }:
let
  inherit (config) nixosModules;
in
{
  # An anonymous account, for a Radicle identity that must not be linked to the
  # human aforemny. It lives in a container, not on the host, and shares
  # aforemny's login password and nothing else: the container gets the generic
  # home-manager modules (shell, editor, jujutsu, ...), but neither aforemny's
  # NixOS user nor his users.aforemny.modules (identity, keys, accounts).
  #
  # The container rides the aforemny identity -- it is present wherever aforemny
  # is active (x1e's default boot, m1/winmax2's aforemny specialisation).
  #
  # Log in with `machinectl login anonymous`, or from root with
  # `machinectl shell anonymous@anonymous`.
  nixosModules.anonymous =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    lib.mkMerge [
      # The container rides the aforemny identity by default; a host may still
      # set identities.anonymous.enable = false to opt out.
      { identities.anonymous.enable = lib.mkDefault config.identities.aforemny.enable; }
      (lib.mkIf config.identities.anonymous.enable (
        let
          persist = "/persist/containers/anonymous";
        in
        {
          containers.anonymous = {
            autoStart = true;
            bindMounts = {
              # Only the password hash, not the rest of /run/agenix.
              "/run/hashed-password" = {
                hostPath = config.age.secrets.aforemny-hashed-password.path;
                isReadOnly = true;
              };
              # The container's root lives on the host's rootfs and is wiped with
              # it; this is what it keeps (see `state` below).
              "/persist" = {
                hostPath = persist;
                isReadOnly = false;
              };
            };
            config = {
              imports = [
                nixosModules.homeManager
                nixosModules.jujutsu
                nixosModules.persistence
                nixosModules.state
                "${sources.impermanence}/nixos.nix"
              ];
              environment.persistence."/persist" = { };
              # The host's, with its overlays and permitted insecure packages.
              nixpkgs.pkgs = pkgs;
              system.stateVersion = "26.05";
              users.mutableUsers = false;
              # The container's root has no password: only the host's root
              # reaches it (`machinectl shell anonymous`).
              users.allowNoPasswordLogin = true;
              users.users.anonymous = {
                # The container shares the host's uids; 1000 is aforemny there.
                uid = 1001;
                isNormalUser = true;
                hashedPasswordFile = "/run/hashed-password";
              };
              # The anonymous user keeps whatever the generic home-manager modules
              # persist -- shell history, and `.radicle` (the pseudonymous node
              # identity) via homeManagerModules.radicle. The threat model only
              # requires unlinking it from the human, not resisting forensic
              # correlation, so nothing is forced off.
              environment.systemPackages = [ pkgs.radicle-node ];
            };
          };
          systemd.tmpfiles.rules = [
            "d ${persist} 0700 root root -"
            # Keep the host's users out of the container's files.
            "d /var/lib/nixos-containers 0700 root root -"
          ];
        }
      ))
    ];
}
