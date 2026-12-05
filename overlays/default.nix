{ inputs, ... }:
{
  additions =
    final: _prev:
    import ../pkgs {
      pkgs = final;
      lib = _prev.lib;
    };

  modifications =
    final: prev:
    let
      lib = final.lib;
    in
    {
      lxappearance = prev.lxappearance.overrideAttrs (oldAttrs: {
        postInstall = ''
          wrapProgram $out/bin/lxappearance --prefix GDK_BACKEND : x11
        '';
      });
      opensnitch-ui = prev.opensnitch-ui.overrideAttrs (oldAttrs: {
        propagatedBuildInputs = oldAttrs.propagatedBuildInputs ++ [ prev.python3Packages.qt-material ];
      });
      xdg-desktop-portal-hyprland =
        inputs.hyprland.packages.${final.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
      age-plugin-yubikey =
        inputs.nixpkgs-unstable-small.legacyPackages.${final.stdenv.hostPlatform.system}.age-plugin-yubikey.overrideAttrs
          (oldAttrs: {
            nativeBuildInputs = oldAttrs.nativeBuildInputs or [ ] ++ [ final.makeWrapper ];
            postInstall = oldAttrs.postInstall or "" + ''
              wrapProgram $out/bin/age-plugin-yubikey --prefix LD_LIBRARY_PATH : ${final.pcsclite.lib}/lib
            '';
          });
      davfs2 = inputs.nixpkgs-stable.legacyPackages.${final.stdenv.hostPlatform.system}.davfs2;
      rom = inputs.rom.packages.${final.stdenv.hostPlatform.system}.rom.overrideAttrs (oldAttrs: {
        # Delegate to Nix's Zsh completer instead of duplicating its command list.
        postInstall =
          (oldAttrs.postInstall or "")
          +
          # bash
          ''
            mkdir -p "$out/share/zsh/site-functions"
            cat > "$out/share/zsh/site-functions/_rom" <<'EOF'
            #compdef rom
            local -a words=( "''${words[@]}" )
            words[1]=nix
            _normal
            EOF
          '';
      });
    };
}
