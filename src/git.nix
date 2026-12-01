{
  homeManagerModules.git = {
    programs.git = {
      enable = true;
      ignores = [ "*~" ];
      signing.format = null;
      settings.user.rebase.autoStash = true;
    };
  };
  users.aforemny.modules = [
    {
      programs.git.settings.user = {
        name = "Alexander Foremny";
        email = "aforemny@posteo.de";
      };
    }
  ];
}
