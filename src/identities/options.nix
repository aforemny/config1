{
  # Identities are opt-in personas a host (or a boot specialisation) turns on.
  # They are orthogonal to `tags` (which describe hardware/role capabilities):
  # an identity decides *who* a booted system belongs to, a tag *what* it can
  # do. Nothing enables an identity by default, so a host carries a human login
  # only where it explicitly asks for one.
  #
  #   aforemny   Alexander's personal OS: his login (uid 1000), home-manager
  #              identity (git/gnupg/jujutsu/pass/neomutt) and the anonymous
  #              Radicle container. Opt-in per laptop.
  #   anonymous  A Tor-only Radicle container, pseudonymous and machine-bound,
  #              never linked to the human. Part of the aforemny profile, so it
  #              is present wherever aforemny is active (see users/anonymous.nix).
  #   strom      A gamepad/handheld OS whose session is niri with strom-launcher
  #              on top (winmax2's default boot).
  #   terminal   A home-terminal OS: a niri desktop that opens the Home
  #              Assistant dashboard as a kiosk on login (m1's default boot).
  #
  # Root login (password + SSH key) is NOT an identity; it is always on, see
  # src/root-access.nix.
  nixosModules.identities =
    { lib, ... }:
    {
      options.identities = {
        aforemny.enable = lib.mkEnableOption "Alexander's personal identity";
        anonymous.enable = lib.mkEnableOption "the anonymous Radicle container";
        strom.enable = lib.mkEnableOption "the strom gamepad OS";
        terminal.enable = lib.mkEnableOption "the home-terminal OS";
        terminal.url = lib.mkOption {
          type = lib.types.str;
          # TODO: point this at the Home Assistant instance this terminal
          # controls (e.g. http://<ha-host>.lan:8123).
          default = "http://homeassistant:8123";
          description = "URL the terminal identity opens as a kiosk on login.";
        };
      };
    };
}
