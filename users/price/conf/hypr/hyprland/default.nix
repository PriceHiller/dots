{
  config,
  inputs,
  pkgs,
  ...
}:
let
  luaDir = "${config.home.homeDirectory}/.config/home-manager/users/price/conf/hypr/hyprland/lua";
  hyprcapture = inputs.hyprcapture.packages.${pkgs.stdenv.hostPlatform.system}.hyprcapture;
in
{
  # All Hyprland configuration lives in `./lua/`. The legacy nix-defined
  # configs (`./appearance.nix`, `./bindings.nix`, `./monitors.nix`,
  # `./window-rules.nix`) are retained for reference but no longer imported.
  wayland.windowManager.hyprland = {
    enable = true;
    package = null;
    portalPackage = null;
    configType = "lua";
    extraConfig = ''require("./lua")'';
    plugins = [
      # HyprCapture 0.7.0 expects a single radius; Hyprland now returns per-corner radii.
      (hyprcapture.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/plugin/artifact_capture.cpp \
            --replace-fail 'window->presentation().rounding()' 'window->presentation().rounding().max()'
        '';
      }))
    ];
  };

  home.packages = with pkgs; [
    tesseract
  ];

  xdg.configFile."hypr/lua" = {
    source = config.lib.file.mkOutOfStoreSymlink "${luaDir}";
    force = true;
  };
}
