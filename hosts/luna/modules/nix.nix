{ config, pkgs, ... }:
let
  nix-build-dir = "/nix/build/";
in
{
  systemd.tmpfiles.settings = {
    "10-cleanup-nix-build-dirs-on-boot" = {
      "${nix-build-dir}" =
        let
          # System uses `noatime`
          ageBy = "bmBM";
        in
        {
          # Clean up the build directory on boot and ensure it exists
          "d!" = {
            group = "root";
            user = "root";
            mode = "0700";
            age = "${ageBy}:0";
          };
          d = {
            group = "root";
            user = "root";
            mode = "0700";
          };
        };
    };
  };
  nix = {
    package = pkgs.nixVersions.latest;
    settings = {
      # Override the build-dir so it points to a path that _isn't_ mounted on `tmpfs`.
      # If we have large-ish build artifacts in `tmpfs` that can quickly exceed the storage size of
      # the volume and cause the nix daemon to fail due a lack of memory
      build-dir = nix-build-dir;
      max-jobs = "auto";
      experimental-features = [
        "pipe-operators"
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
      trusted-users = [
        "@wheel"
        "nix-ssh"
      ];
      trusted-public-keys = [
        "nix.cache.pricehiller.com-1:itknnAnhCcMXhaRfY9AxCBlaa8CaNWfvEeVx007yfYA="
      ];
      secret-key-files = [ config.age.secrets.nix-cache-signing-key.path ];
    };
    gc = {
      automatic = true;
      options = "--delete-older-than 7d";
      dates = "weekly";
    };

    sshServe = {
      enable = true;
      trusted = true;
      write = true;
      keys = [
        "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAAkKnrPyaolnGEycH2DFC3RYb5JRgf1pbg1wzXvOgEbzcMcd5BIMDTOvbXx4dKVlOfU/T6y7cmJUcjfZUr1vVWfwMfL5d2HXoYs86ObZrLjVTicGwMnwvFtPmQ6r2410rtyAoA6r82hUA6KGShrI6zziio8qwyePLuxMAWYXv5NJi6xuKF9wr4eSMtn5OUqqwlJFNGMAlozowgj+iKUxCoWHxFSnuTSyLLJz7SLI+a7iLwUEDyDu8oCuRFcV1+HnVNoOyrbhgyIqrMfJvbGmS2LckxGoY+caOfIPy8KS3oFkaJIi3BUXbm3T/T5UzYFM0qigpCk8tYp/7hpzpkSRFa9FIuvtoBOiGLxElnBFR5FPr1tMGx1JslNXeUZk+EluOyuINHJ1h+MxgWBn8k2JaaEMd4kGgBzWLmSAHrnztVC4d3nLehDSbgDa4JUq+arX4dHWTGKMy1kQ2tcvIsCnuC5bk61CMQA7VDeB0lGolavWK8BtHja/CT9ricczQJCkbm+/JPbNfdA5kELPd2RMTKYAd+iAeK1Ljp/nMTlChQ9/imNJ/8Zq4Wyp7BhHBXnnPRrN7kz5S6deqaymWhXqgKnOep13gAL+SanYbDl1qEhAo59JfV1uMiyQrPy2215sJWcbnu/aIijaMg9rTRxOax9b3P/fGzV0fIkbVpojJg+vdHQibyI3mnTo7Ml7OQPPuQWZsBUJ0s6kELl2HWshAxPIR0yoIlKQ3gguAygHKo0tfua3qYGvhwrRXgR9MxrrQU2PONh23gfR/OQ1bzjWFmrHFJDaem/vO6IjJXikw3TxPu2GPiDyrTK2U74I5va7T8aBzW40b4ogTOIytDVjH7Qlkr6QH6kFfyWFYYBbrOslP/XkRZCLMtsO2XyFNLigFiJYsrCHu/shhjDTH0kFUH0gduD+neZenFwXWbpaUoaNR0ALP9Zpe/8ikBHAZNLHiCOV3SW80mCuc9Gqd8rCanhBT5bcD16QYxxDOfA0+ajA4zP+WQdCm3Vs9n+xh1XWNz6gSiS71jSKiy9DF3ydQ66/GyMCr9jnaTQinsugIk5xEh2TWsdOtM3RxC0e2wtxthSAsm5Ls3R1BG7hpjN9CVXQymEpy322ctRVNqwFunobZHi4gA1vw5qHDNGdLSZpe3ny+pl9G2C58TmW1pm08XTxkD95wVLiC9+2gOe2RovbgkMTbmfD2NLe8ejp4vIKjKFegrUmgmkaQkrzGgGIxsiZMNiAjozdcgcpilaL/70pcZf/sOInWGu0MU7RqSUyDqAitkYphJNQfgpm5uf7kij6xKfiDbJ7lRRYSpMSDMsi55oNxzPawdpDhyKfRI7ZAqBmiC3Zb85oL3Wa/v75wZ+4upUq6EDeM+ROEz5VSTIHOo/hDHxP/H4hWgUSUUlxLUA1Lm+sj8PycX42FXECqhHDPe9vu8bmOnD54vdtOU+6IRJoOAZv8E6er0FAXz2uv3bu10TZh58m+1c19iJe7Zpu1LTn1c1gBR0PG0wYoFhVGlnXqP8GSU+Z6VpzLDEbmXrByc3tlS/sui+zl2S1C6JYQB5EW7BxLphvsEeohBE5XvTf7Or7dbnDiVdc3BZPrLPAXGHITCP8PAxr7PfZT0Xd6lDBssUSgeGxWCNwqXJxY4PQOq++FkcfyBFNDb6xW6nYcz3HtSZppr5spyQjBVaY48LvIor9ruhSjUMeM++zllxmYSIJOCZbiTXpBB0FBIKr3xeJX0Pw2KNjz3q6uBvHtrZxzbHA7Bwo5eLtX7Y2et7u70G7J95PhyPEYprOE price@orion"
      ]
      ++ config.ext.services.openssh.rootAuthorizedKeys;
    };
  };

  services.openssh.settings.AllowUsers = [ "nix-ssh" ];
}
