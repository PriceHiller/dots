{ ... }:
{
  services.tlp = {
    enable = true;
    settings = {
      TLP_PROFILE_BAT = "SAV";
      # The XPS firmware offers quiet instead of TLP's default low-power.
      PLATFORM_PROFILE_ON_SAV = "quiet";

      # Let intel_pstate use the hardware minimum in every profile.
      CPU_MIN_PERF_ON_AC = 0;
      CPU_MIN_PERF_ON_BAT = 0;
      CPU_MIN_PERF_ON_SAV = 0;

      # Restore turbo when leaving power-saver for performance or balanced.
      CPU_BOOST_ON_AC = 1;
      CPU_BOOST_ON_BAT = 1;
      CPU_BOOST_ON_SAV = 0;
    };
  };
}
