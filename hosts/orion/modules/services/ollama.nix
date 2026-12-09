{ pkgs, ... }:
{
  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
    syncModels = true;
    loadModels = [
      "qwen3-embedding:0.6b"
    ];
  };

  # DynamicUser makes /var/lib/ollama a symlink to this backing directory.
  environment.persistence.ephemeral.directories = [ "/var/lib/private/ollama" ];
}
