{ lib, ... }:
let
  hostPubkeys = {
    ap = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJzkL8jBVIVrKsHvbrcFXGSZPYp5Gzb01H73bmaLeONZ";
    apu = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGL/D6K8Ks28fv78FUUTS/6h8H26bJcHdfdfqAwgQqjU";
    apostolforemny = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILbNdFmCdz0qOPs7gFrdx2dT4lD1yWMYyLlYH9nTf0t+";
    m1s = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKlBWx3JvdDL0B+e4eJ2Cp4Gx6Y/ns1++VzXWvMzbDy/";
    m1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN1sp46+MP5LXrV/OZyD+RDt4LT7xwDDkC3lvx8pzgKL";
    tower = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE3kGQEQx8+drQ1D9VrmZXVfcit0fGV+4oTlHk54DtTl";
    x1e = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMEGzN8otuEUuPGZMYA//RNg0seXYtlGX9KGOYAZstQf";
    pinebookpro = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILy5IKayvvJox1Kw/S4hi9FfGJtVHkH3XADdNnqQKeXQ";
    winmax2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILR/X/HXjWXRh7lwGT7u4VdgDQl+BJbXon4121OH7yqP";
  };
in
{
  # Exposed so other modules can reference a host key without re-hardcoding it
  # (e.g. syncoid's knownHosts entry for tower).
  options.hostPubkeys = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    description = "SSH host public keys, keyed by host name.";
  };
  config.hostPubkeys = hostPubkeys;
  config.systems = lib.mapAttrs (system: hostPubkey: {
    modules = [ { age.rekey = { inherit hostPubkey; }; } ];
  }) hostPubkeys;
}
