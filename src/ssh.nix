{
  nixosModules.ssh =
    { config, lib, ... }:
    {
      # mosh on workstations: roaming, sleep-surviving sessions alongside ssh
      # (which mosh still uses to log in and start mosh-server). Opens UDP
      # 60000-61000 in the firewall.
      programs.mosh.enable = lib.mkIf config.tags.workstation true;
      services.openssh = {
        enable = true;
        settings = {
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
        };
      };
      networking.firewall.allowedTCPPorts = [ 22 ];
      state = {
        files = [
          "/etc/ssh/ssh_host_ed25519_key"
          "/etc/ssh/ssh_host_ed25519_key.pub"
          "/etc/ssh/ssh_host_rsa_key"
          "/etc/ssh/ssh_host_rsa_key.pub"
        ];
      };
      services.fail2ban.enable = true;
      # Ban database; without it every reboot forgives all banned hosts.
      state.directories = [ "/var/lib/fail2ban" ];
      systemd.services.fail2ban.unitConfig.RequiresMountsFor = [ "/var/lib/fail2ban" ];
    };
  # known_hosts (and anything else ssh writes). Persist the directory even
  # though home-manager links keys into it: a persisted known_hosts *file*
  # breaks ssh-keygen -R, which replaces it by rename.
  homeManagerModules.ssh = {
    state.directories = [ ".ssh" ];
  };
}
