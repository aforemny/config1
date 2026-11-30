{
  systems.tower.modules = [
    {
      networking = {
        hostId = "c32250b5";
        hostName = "tower";
        tempAddresses = "disabled";
      };
      tags.graphical = false;
      # tower has no TPM. With systemd's TPM2 support on, anything pulling in
      # tpm2.target (user-secrets-seal, src/user-secrets.nix) waits 90 s for
      # /dev/tpm0 -- long enough to time out other units of a deploy.
      systemd.tpm2.enable = false;
      boot.initrd.systemd.tpm2.enable = false;
    }
    (
      # TODO reconcile with wifi profile
      { lib, ... }:
      {
        networking.networkmanager.ensureProfiles.profiles.apu.ipv6 = {
          addr-gen-mode = lib.mkForce "eui64"; # TODO
          token = "::5143:4fdf:f468:2801";
        };
      }
    )
  ];
}
