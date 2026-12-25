{
  homeManagerModules.minecraft =
    { pkgs, ... }:
    let
      # /tmp is mounted noexec, but Java (LWJGL, JNA, netty) extracts native
      # libraries to java.io.tmpdir and loads them from there. Prism drops
      # JAVA_TOOL_OPTIONS and the like from the environment, and only its global
      # JvmArgs setting silences its warning, so set it there before launch. An
      # already configured java.io.tmpdir is left alone.
      setJavaTmpdir = pkgs.writeShellScript "prismlauncher-set-java-tmpdir" ''
        PATH=${pkgs.coreutils}/bin:${pkgs.gnugrep}/bin:${pkgs.gnused}/bin
        tmpdir=''${XDG_CACHE_HOME:-$HOME/.cache}/PrismLauncher/tmp
        cfg=''${XDG_DATA_HOME:-$HOME/.local/share}/PrismLauncher/prismlauncher.cfg
        arg=-Djava.io.tmpdir=$tmpdir
        mkdir -p "$tmpdir"
        # Prism creates the file on its first run.
        [ -e "$cfg" ] || exit 0
        if ! grep -q '^JvmArgs=' "$cfg"; then
          sed -i "s|^\[General\]$|&\nJvmArgs=\"$arg\"|" "$cfg"
        elif ! grep -q '^JvmArgs=.*java\.io\.tmpdir' "$cfg"; then
          sed -i -E "s|^JvmArgs=\"?(.*[^\"])?\"?$|JvmArgs=\"$arg \1\"|" "$cfg"
        fi
      '';
      prismlauncherWithZenity = pkgs.prismlauncher.override {
        additionalPrograms = [ pkgs.zenity ];
      };
      prismlauncher = pkgs.symlinkJoin {
        inherit (prismlauncherWithZenity) name meta;
        paths = [ prismlauncherWithZenity ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/prismlauncher --run ${setJavaTmpdir}
        '';
      };
    in
    {
      home.packages = [ prismlauncher ];
      state.directories = [ ".local/share/PrismLauncher" ];
    };
}
