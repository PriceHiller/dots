{ config, pkgs, ... }:
{
  age = {
    ageBin = "PATH=${pkgs.age-plugin-yubikey}/bin:$PATH ${pkgs.age}/bin/age";
    identityPaths = [
      (config.environment.persistence.ephemeral.persistentStoragePath + "/age/age-key")
    ];
  };
}
