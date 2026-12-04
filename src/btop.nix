{
  # btop polls every 100ms from the start, instead of its 2000ms default.
  # A wrapper rather than btop.conf, so it holds for root and every host
  # alike; `+`/`-` still adjust the rate at runtime.
  overlays.btop = _: super: {
    btop = super.symlinkJoin {
      inherit (super.btop) name meta;
      paths = [ super.btop ];
      nativeBuildInputs = [ super.makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/btop --add-flags "--update 100"
      '';
    };
  };
}
