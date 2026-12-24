{ inputs, pkgs, ... }:
let
  opencodeDesktop = inputs.opencode.packages.${pkgs.stdenv.hostPlatform.system}.opencode-desktop;
in
{
  services.envfs.enable = true;
  programs = {
    nix-ld = {
      enable = true;
      libraries =
        with pkgs;
        [
          sqlite
          stdenv.cc.cc
          glibc.static
          glibc
          openssl
          libssh
          libsodium
          systemd
          zlib
          zstd
          curl
          attr
          bzip2
          acl
          util-linux
          xz
        ]
        # OpenCode downloads its browser and Office preview engines at runtime.
        ++ opencodeDesktop.passthru.nixLdLibraries;
    };
  };
}
