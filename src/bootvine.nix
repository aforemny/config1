{ lib, ... }:
{
  nixosModules.bootvine = {
    services.bootvine.enable = true;
  };

  # tower's boot asks for zdata's ZFS passphrase on the console, which
  # bootvine's live tree draws over.
  systems.tower.modules = [ { services.bootvine.enable = lib.mkForce false; } ];
}
