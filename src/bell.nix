{
  # No audible bell anywhere. Already silent without help: readline (NixOS's
  # /etc/inputrc sets bell-style none), neovim (belloff=all by default) and
  # PipeWire's X11 bell (off in pipewire.nix).
  nixosModules.bell = {
    # The PC speaker: console/TTY beeps (and the one on apu's board).
    boot.blacklistedKernelModules = [
      "pcspkr"
      "snd_pcsp"
    ];
    # kitty otherwise plays the bell as a sound.
    programs.kitty.config.settings.enable_audio_bell = "no";
  };
}
