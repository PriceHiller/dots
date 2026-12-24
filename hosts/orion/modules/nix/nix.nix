{
  config,
  inputs,
  outputs,
  pkgs,
  clib,
  ...
}:
let
  luna = outputs.nixosConfigurations.luna.config;
  lunaHost = "${luna.networking.hostName}.hosts.${luna.networking.domain}";
  lunaPort = toString (builtins.head luna.services.openssh.ports);
  cacheHost = "nix.cache.${luna.networking.domain}";
  nix-netrc-path = "/run/nix-cache-config";
in
{
  age.secrets.nix-access-tokens = {
    mode = "440";
    group = "wheel";
  };

  nixpkgs.config.allowUnfree = true;

  programs.nh = {
    enable = true;
    clean.enable = true;
    clean.extraArgs = "--keep 5 --keep-since 7d";
    flake = "/home/users/price/.config/home-manager/";
  };

  systemd.services.generate-nix-cache-config = {
    description = "Generate nix cache config with credentials";
    wantedBy = [ "nix-daemon.service" ];
    before = [ "nix-daemon.service" ];
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = config.age.secrets.basic-auth-env.path;
      ExecStart =
        let
        in
        pkgs.writeShellScript "gen-nix-config" ''
          echo "machine ${cacheHost}" >> ${nix-netrc-path}
          echo "login $BASIC_AUTH_USERNAME" >> ${nix-netrc-path}
          echo "password $BASIC_AUTH_PASSWORD" >> ${nix-netrc-path}
          chmod 440 ${nix-netrc-path}
          chown root:wheel ${nix-netrc-path}
        '';
      RemainAfterExit = true;
    };
  };

  nix = {
    package = pkgs.nixVersions.latest;
    distributedBuilds = true;
    buildMachines = [
      {
        hostName = "${lunaHost}:${lunaPort}";
        protocol = "ssh";
        sshUser = "nix-ssh";
        sshKey = config.age.secrets.ssh-automation-key.path;
        systems = [ "x86_64-linux" ];
        maxJobs = 16;
        supportedFeatures = [ "big-parallel" ];
      }
    ];
    nixPath = [
      "nixpkgs=${inputs.nixpkgs}"
      "home-manager=${inputs.home-manager}"
    ];
    extraOptions = ''
      !include ${config.age.secrets.nix-access-tokens.path}
      netrc-file = ${nix-netrc-path}
    '';
    settings = {
      # Make the download buffer 256 mb
      download-buffer-size = 256 * (clib.pow 2 20);
      # Allow more connections in parallel to fetch files
      http-connections = 50;
      # If a nix build fails, we want to hang onto its build directory for debugging
      keep-failed = true;
      auto-optimise-store = true;
      commit-lock-file-summary = "build(nix): update flake.lock";
      experimental-features = [
        "pipe-operators"
        "nix-command"
        "flakes"
        "ca-derivations"
        "recursive-nix"
        "dynamic-derivations"
      ];
      use-xdg-base-directories = true;
      allowed-users = [
        "@wheel"
        # DynamicUser services have no /etc/group entry, so group-based checks
        # fail. Allow the dynamic username directly.
        "nix-post-build-hook-queue"
      ];
      trusted-users = [
        "@wheel"
      ];
      log-lines = 100;
      builders-use-substitutes = true;
      max-jobs = "auto";
      secret-key-files = [ config.age.secrets.nix-cache-signing-key.path ];
    };
  };

  services.eph =
    let
      client = {
        enable = true;
        clientUser = "price";
      };
    in
    {
      nixRelay = client;
      systemdProxy = client;
      telemetry = client // {
        nvidia.enable = true;
      };
    };

  services.nix-post-build-hook-queue = {
    enable = true;
    signingPrivateKeyPath = config.age.secrets.nix-cache-signing-key.path;
    sshPrivateKeyPath = config.age.secrets.ssh-automation-key.path;
    uploadTo = "ssh://nix-ssh@${cacheHost}:${lunaPort}";
  };

  programs.ssh.knownHostsFiles = [
    (
      let
        knownHost = host: if lunaPort == "22" then host else "[${host}]:${lunaPort}";
        gitHost = "git.${luna.networking.domain}";
        lunaPub = "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVABypOg2i35AGfHv6PnOwhU3GpVImb8Gx2Nuyaqcoeq2bpo/I3+0nA2P4OCfISy9FlhxsvM9R1fE7INy4kdzRwm6FGWWK+V3gT1EO4thIPqWf/BK5yToI7BO9MUtQgSZnH+hH+g5CHCtEDywmOpEdHTBu/lTcJYU3NVels5H3u2XNTFG3o6pHoCdjkwyXFnD3NIuNHWWBd+gpKJ6/D2etuICXCzWIlafFjQHTEjkEz7I1SYff7Le03/Bh3xrDUd11rvjUiDBaM39O9cIaSxLnVN/VOAd69gWRfWrfoJLEOXWoI3c/FchD60y4ZFQb5jHSeoLukwtRd/9tgt0fbiHa7GzGGOVLIDSVhaE24BBT3SkQ07KNguE9AtuJ3FxaPDO4EQqWS496x6rcG+vwgLOoTMV9ZHhevmxodz4UJpJqDTwaxwuX5oycZHsUj4+BI9fiQt5m7PcB7ypJHuKXLNba+A1GO/dcK+fG5+gpFka+yy2J6eKZL9jWMdCDh0hDya77XOi1H2DerL+juK6L13g2+vKHI983Qv2BMZLVmOJMqSGeMxNgs22aC7c7h0cj5d9waB8jqp1EvqX7dP9zvm4nvAnfoq0tJLXnVF3Shm5u5iFFRWQKGG/XMfPt0mlFbdgwIAHgr4opSj/rWm2LdO0PR64lcBXIuxdHUkgeqi98YVswgCV2MgDV26u8qc1LIHkwMoOXITRrJsBg/Q72I88IWVU7H/qWC7nj/RE5v1wWMlCVgX+zphjnc8neAAWdPVed6cADZk67bZ+Y4vJjDHMAHD25Rl333U6n/Wk9fmYYk7xA0rMwsBpJd9I3uui7YykJgllTnwYbvRVlSvXdJwUxFe/d/N0wLcyI8Q7MmBYd8sbeB2SCpPl9vuLoyiZ7Jm9fhnIVahs5MGYj+staGa/poo6H3zvRf7id4lIDuQKX5VlnfF9Tszj4plxFZYe5io+WiC3GAq70Uwjmvbl0As8E7qCu+rqpLFhXraGenvjIOX5ZA23FTj68K+e7TwOBu5c6QGoFrPjEZUnIwAQsMrhO+o0ZXULiZZ/3CcDC9bCgJ5EbQTmBjODa7/s1eograAwsvqaVqVv5UXLttycNUveeJ6OvKBP/JveH3DuB16vVL7SrETyNYsj2J4Sj/GRs9TXnprquBMgRiW7AqhLJVxgMFb41ptal1Id6d/91S2Ytk1vZ6aBNQKvXdPKVqv7pBqSytAJf+6dCt5FarJOvVHddC5ahx753BQBp83UdZa2faaW8O4D3XJ9TbS1pcbh0KWZkeFJSY8VVicXjrpRe7FCDXCB9Vaq7HHZGZDF+tymaXfs/blDwqcHXbZur77yFBIBT4W13R9EZnea85CO6BguQOIbwOVliXael4t5cisKSqZZmaRUANf++Gulnz6eYerP6sKaQGx9hw2JJ96us4b2yV2w2susR21dt06qT/djlfCHQ4QNJFMPFHMXdHYNY5RxRgoHbpnqHcv4oG0My2bhukPX8gPD+Mwqu37FCovk0hbN2jpHuOf+i4FeX1180aJgpFdQgtkCksGxt1/AwsazhjFi9zrt3NDOGXH3Cn7FzZlqetZiGk6ZpfsF8oj36K8/eMVBkL5B+8BhXt/tiSckGhLRKAt/NTAP4D+orlfVLDQ/tZfcTXtFdIQyx9Y8n2OrqibPerRXEskexBfaNVuRr2opVeymxI8uHEtoGZMhwz7ZVV13YWQMloD7eIG0lj1uPX2tDLLVE7DBp+/TSp5am/LAIDBubxJykEhZYQHSZ4KRo3MCN5aPq4RqoeiT8oA8z+ root@luna";
      in
      pkgs.writeText "luna" ''
        ${knownHost lunaHost} ${lunaPub}
        ${knownHost gitHost} ${lunaPub}
        ${knownHost cacheHost} ${lunaPub}
      ''
    )
  ];
}
