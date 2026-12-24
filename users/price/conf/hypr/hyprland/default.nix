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
      # Adapt HyprCapture 0.7.0 to Hyprland's namespaced managers and per-corner radii.
      (hyprcapture.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          sed -i \
            -e 's|managers/SessionLockManager.hpp|sessionLock/SessionLockManager.hpp|' \
            -e 's|managers/SeatManager.hpp|seat/SeatManager.hpp|' \
            -e 's|hyprland/src/managers/|hyprland/src/|' \
            -e 's/g_pSessionLockManager/SessionLock::mgr()/g' \
            -e 's/g_pSeatManager/Seat::mgr()/g' \
            -e 's/g_pInputManager/Input::mgr()/g' \
            -e 's/g_pEventLoopManager/EventLoop::mgr()/g' \
            -e 's/CEventLoopTimer/EventLoop::CEventLoopTimer/g' \
            -e 's/g_pCompositor/Core::compositor()/g' \
            -e 's/g_pHyprRenderer/Render::renderer()/g' \
            -e '/^using Render::GL::g_pHyprOpenGL;$/d' \
            -e 's/g_pHyprOpenGL/Render::GL::gl()/g' \
            src/plugin/*.{cpp,hpp,inc}
          substituteInPlace src/plugin/artifact_capture.cpp \
            --replace-fail 'window->presentation().rounding()' 'window->presentation().rounding().max()'
          sed -i '/WindowMetadata\.hpp>/i #include <hyprland/src/desktop/view/window/Window.hpp>' src/plugin/artifact_capture.cpp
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
