{
  config,
  host,
  lib,
  ...
}:
let
  cfg = config.nomos.darwin.workstation;
in
{
  options.nomos.darwin.workstation = {
    enable = lib.mkEnableOption "macOS interactive workstation defaults";
  };

  config = lib.mkIf cfg.enable {
    system.defaults = {
      NSGlobalDomain = {
        KeyRepeat = 1;
        InitialKeyRepeat = 10;
        ApplePressAndHoldEnabled = false;
        AppleKeyboardUIMode = 3;
        AppleShowAllExtensions = true;
        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticDashSubstitutionEnabled = false;
        NSAutomaticPeriodSubstitutionEnabled = false;
        NSAutomaticQuoteSubstitutionEnabled = false;
        NSAutomaticSpellingCorrectionEnabled = false;
      };

      finder = {
        AppleShowAllFiles = true;
        ShowPathbar = true;
        ShowStatusBar = true;
        FXDefaultSearchScope = "SCcf";
        FXPreferredViewStyle = "Nlsv";
        FXEnableExtensionChangeWarning = false;
        _FXSortFoldersFirst = true;
      };

      desktopservices = {
        DSDontWriteNetworkStores = true;
        DSDontWriteUSBStores = true;
      };

      dock = {
        autohide = true;
        autohide-delay = 0.0;
        autohide-time-modifier = 0.0;
        show-recents = false;
        orientation = "bottom";
        tilesize = 36;
        mru-spaces = false;
        minimize-to-application = true;
      };

      trackpad = {
        Clicking = true;
        TrackpadRightClick = true;
      };

      screencapture = {
        location = "/Users/${host.user}/Pictures/screenshots";
        disable-shadow = true;
        type = "png";
      };
    };
  };
}
