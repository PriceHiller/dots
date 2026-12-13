{
  config,
  lib,
  ...
}:
{
  programs = {
    zoxide = {
      enable = true;
      enableZshIntegration = true;
    };
    zsh = {
      enable = true;
      dotDir = "${config.xdg.configHome}/zsh-dotdir";
      enableCompletion = false;

      history = {
        size = 1100000;
        save = 1000000;
        extended = true;
        expireDuplicatesFirst = true;
        findNoDups = true;
        ignoreDups = true;
        ignoreSpace = true;
        share = true;
      };

      initContent = lib.mkMerge [
        "export _ZO_DOCTOR=0"
        "unsetopt INC_APPEND_HISTORY_TIME"
        (builtins.readFile ./init-extra.zsh)
      ];
    };
  };
}
