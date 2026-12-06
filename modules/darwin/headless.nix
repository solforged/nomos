{
  config,
  lib,
  ...
}:
let
  cfg = config.nomos.darwin.headless;
in
{
  options.nomos.darwin.headless = {
    enable = lib.mkEnableOption "always-on headless macOS power and recovery settings";
  };

  config = lib.mkIf cfg.enable {
    power = {
      restartAfterPowerFailure = true;
      restartAfterFreeze = true;
      sleep = {
        computer = "never";
        harddisk = "never";
        allowSleepByPowerButton = false;
      };
    };
  };
}
