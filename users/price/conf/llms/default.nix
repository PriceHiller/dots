{ inputs, pkgs, ... }:
let
  opencodePackages = inputs.opencode.packages.${pkgs.stdenv.hostPlatform.system};
  opencode = opencodePackages.opencode;
  opencodeDesktop = inputs.opencode.packages.${pkgs.stdenv.hostPlatform.system}.opencode-desktop;
  opencodeWithLibstdcxx = pkgs.symlinkJoin {
    name = "opencode-with-libstdcxx";
    paths = [ opencode ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm "$out/bin/opencode" "$out/bin/opencode2"
      makeWrapper ${opencode}/bin/opencode "$out/bin/opencode" \
        --prefix LD_LIBRARY_PATH : ${pkgs.stdenv.cc.cc.lib}/lib
      ln -s opencode "$out/bin/opencode2"
    '';
  };
in
{
  imports = [
    inputs.Eph.homeManagerModules.default
    inputs.hex.homeManagerModules.hex
  ];
  home.packages = with pkgs; [
    chatgpt
    opencodeWithLibstdcxx
    opencodeDesktop
  ];

  programs = {
    hex = {
      enable = true;
      autostart = true;
    };
    eph = {
      enable = pkgs.stdenv.hostPlatform.isLinux;
      opencode.enable = true;
    };
  };
}
