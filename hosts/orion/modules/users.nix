{
  pkgs,
  config,
  lib,
  ...
}:
{
  users.groups = {
    price = { };
    lpadmin = { };
  };
  users.mutableUsers = false;
  users.users = {
    root.hashedPasswordFile = config.age.secrets.users-root-pw.path;
    price = {
      isNormalUser = true;
      extraGroups = lib.mkMerge [
        [
          "wheel"
          "keyd"
          "lpadmin"
          "systemd-journal"
          "fuse"
          (lib.mkIf config.virtualisation.docker.enable "docker")
          (lib.mkIf config.programs.wireshark.enable "wireshark")
        ]
        (lib.mkIf config.virtualisation.libvirtd.enable [
          "libvirtd"
          "qemu-libvirtd"
          "kvm"
        ])
        (lib.mkIf config.services.davfs2.enable [
          config.services.davfs2.davGroup
        ])
      ];
      group = "price";
      shell = pkgs.zsh;
      createHome = true;
      hashedPasswordFile = config.age.secrets.users-price-pw.path;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOkWsSntg1ufF40cALcIBA7WZhiU/f0cncqq0pcp+DZY openpgp:0x15993C90"
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAU8TNEgZUnNpbiTqFE8Xp7ptaUHBj25FH82dbY7ubvptROY9PYfXGeXed7MZvpJuqod16epq+wAWZXlaExNZWrmGoWAfvC61VNI5/IM4k+FxXx0drwQmj3UGWdfKYCnAYWQAoRvbSTPhQZtqX72NPThd6IeLfuP4XuE5rkObInHBZx8/Cq/6YKVDZSKKV45XDECy3qb86kgTxY7MsyfaqxxXDr9M+QsQl/Nv9xaFVKoxhJ9Rv8X2ddDHgFStTV4434oRRz7jSThyUQoPXZHvkmHXBS8F4qHb6JFL85oTfkrgVSRzNAn/+2RG5pa1rcK64MiLNb70g+XYwhdisSCiSkerj1MG9eW5fwTyWpeAx89xhKI7w3SimS5CC+evT0mTXeLg+OM4ygD1jJOvGN3RTGFjb7YBw20N96wV9X9J/oju/NgUaJlL0PLkYh5z0AMOxa3E5WDZ+uISUHv+c2ASxIEbb5IJBU1dARg7ZrYuMUkCz8P3XboBWtXgD380+0huw8Uw84BICyP3SSPyAwuCz2PSOOmf9uHKDNyoXXz1ciWnka9qBI7v7hYwaAZZTjoPUv4NoqVuaxeyT+Uf36fOuVj8yeuwNQmoITletAY5TD+STZLAT3B7JfTWJJCCXR3bXMoXpUFJO8SvIAgb+czmm9pCihMhlzc4wjHaogXtj/3In5jIB0cFVZE+iZYXnFoSry9OWu2SJ+HXFkBxXhpYe8jRsuEFLycw5V8F8BLxSf6Iu7rEGhqGx7a/gd2CZLS4fHqWQ80UvCyOv8foVkDGYTw5iVQ3BldqHPZyRkd0lLY0CD/UFXIKPWndVWNKVfwWktPTKcLUM8xMXL3uCxBMGvRmSxiFlq3M4LH8hzbS0xOikClUJYETiOyXF0C51LtV/8+IX/W108hxx0QvhejhED8LEbCpRePPjAfeb0p7RlKy3v3LO5tnlh4JOa+TXAdj0InKyYWeW1vm/aUxxsnEoYzRSfGzkCS5ZbZSFky5KtbGRPYZRiIEH9fVcy7SW+CJgOYMKg+WKFp26rSDWgsSfyRPWWtU4jJyVZ8CkuHX0gBFTQLxAg7eAfLIIXmmpWRmviAM+quiwilu+X+xR2NNbUbUCtzNjLL0BnTLMyOpjOpY9PiIEN8QHqrIizXh0d8Uyx5sOdm/j6L4Mhyc0kWZ7Fp4JhYGa+4Mjpi97v1spqR8wXKUly164O3J0bl161FGIeFYAiKi2KNITKw9wLDPw+ARxRqJHoXNuJfkTBETZJRyXDkc3XdLwJPv+O4gF7CvNRzVcXcTPtSgyn0VWs/W+DWk/EwdCRS1p4CAaOSaLgbA35nf3O9ga8gtKPN3Ugy9MaqoT4m0IuQ9zeZwRhPnXyfsxPVPWWtUYlqO+Oj+CwBh03Njie7RH7cnKzLOvOBoIVrUXXiUbi0kdmkTCbFPUA8TNZap1Ub4GfP2p3B6Aybs71d/pWEQZAxciSvTKG8QfUvrzWzalC9IRDUqV8UBU4sHHsiuOxMcBu51F9BW+Be/2PelsNKTdVIP5wk8uXNuSsKilnYxTN/LGCQX0HVBY2LIG2/nprXuPh3l/jveHU33MCikhLrZU2+5b91856s3gIsYPh0zTUuKFb/erl3ETxCZAM6HdbF5O+0aljou8yeaJXqolktEDJP/3SgbNhrqLj6rYXnhZ2hhdUPkStvDjvg7ejDVXgRyMBY1/cJNtX653N6FeuiGC94NIfmUisyD8g/9p5moLhOj0h+fbMDnnOLNMj7ZTLa1nrPt949qSgJ0p4MvuMXQYsgCorOO1NY0W price@pricehiller.com"
      ];
    };
  };
  environment.persistence.ephemeral.directories = [
    {
      directory = "/home/price";
      user = "price";
      group = "${config.users.users.price.group}";
      mode = "${config.users.users.price.homeMode}";
    }
  ];
  environment.persistence.ephemeral.users = {
    root = {
      files = [
        ".bash_history"
        ".zsh_history"
      ];
    };
  };
}
