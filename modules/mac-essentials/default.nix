# Mac Essentials Universal Module  
#
# Provides essential macOS system configuration and applications.
#
# What this module does:
# - Installs essential macOS applications (Numi calculator, Hidden Bar)
# - Configures comprehensive macOS system defaults (dock, control center, etc.)
# - Sets up wallpaper management with optional wallpaper setting
# - Manages Determinate Nix integration (disables nix-darwin's nix management)
# - Provides consistent macOS UI/UX settings across machines
#
# Imports: ../aerospace (window manager)
#
# Platforms: Home Manager (apps), Darwin (system defaults, wallpaper, nix config)
#
# Configuration options:
# - mac-essentials.wallpaper: Path to wallpaper image (optional)
# - mac-essentials.macUsesDeterminateNix: Enable Determinate Nix mode (default: false)
#
# Key features:
# - Comprehensive system defaults (dark mode, dock, keyboard, trackpad)
# - Automatic wallpaper setting via LaunchAgent and desktoppr
# - Essential productivity apps for macOS workflow
# - Determinate Nix compatibility mode
{
  imports = [
    ../aerospace
  ];

  options = { lib, ... }: {
    mac-essentials = {
      wallpaper = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Path to wallpaper image file. If null, no wallpaper will be set.";
      };
      
      macUsesDeterminateNix = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether this Mac uses Determinate Nix (disables nix-darwin's nix management)";
      };
    };
  };

  home = { pkgs-unstable, inputs, ... }:
    let
      # Generate registry.json content from flake inputs
      registryJson = builtins.toJSON {
        version = 2;
        flakes = pkgs-unstable.lib.mapAttrsToList (name: flake: {
          from = { type = "indirect"; id = name; };
          to = { type = "path"; path = "${flake}"; };
        }) (pkgs-unstable.lib.filterAttrs (_: v: v ? outPath) inputs);
      };
    in {
      home.packages = with pkgs-unstable; [
        numi
      ];

      # Write registry.json to ~/.config/nix/
      # Works with both nix-darwin managed nix AND Determinate Nix
      home.file.".config/nix/registry.json".text = registryJson;
    };

  darwin = { pkgs-unstable, inputs, universalConfig ? {}, ... }: 
    let
      wallpaperPath = universalConfig.mac-essentials.wallpaper or null;
      usesDeterminateNix = universalConfig.mac-essentials.macUsesDeterminateNix or false;
      desktoppr = pkgs-unstable.callPackage ../../packages/desktoppr/package.nix {};
    in {
    imports = [
      inputs.nix-index-database.darwinModules.default
      inputs.determinate.darwinModules.default
    ];

    # System-level so it lands as a real copy in /Applications/Nix Apps:
    # macOS 27 only lets Hidden Bar hide icons when it runs from /Applications.
    environment.systemPackages = [
      (pkgs-unstable.callPackage ../../packages/hidden-bar/package.nix {})
    ];

    # Disable nix-darwin's nix management if using Determinate Nix
    nix.enable = !usesDeterminateNix;

    # On Determinate Nix, nix-darwin's `nix.settings` are ignored. The determinate
    # module instead writes `determinateNix.customSettings` to /etc/nix/nix.custom.conf
    # (which Determinate's nix.conf `!include`s). This is the Darwin mirror of the
    # `trusted-users` set in nixos-essentials.
    determinateNix = {
      # Only take over Nix configuration when this Mac actually runs Determinate Nix.
      enable = usesDeterminateNix;

      # Trust admins so extra substituters / public keys declared via flake
      # nixConfig are honored client-side, instead of being silently ignored
      # (which would fall back to building from source).
      customSettings.trusted-users = [ "root" "@admin" ];
    };

    # Provided by the nix-index-database nixos module
    programs.nix-index-database.comma.enable = true;

    # Set wallpaper using LaunchAgent (if wallpaper path is provided)
    launchd.user.agents = if wallpaperPath != null then {
      setWallpaper = {
        serviceConfig = {
          ProgramArguments = [
            "${desktoppr}/bin/desktoppr"
            "${wallpaperPath}"
          ];
          RunAtLoad = true;
          StandardOutPath = "/tmp/wallpaper-set.log";
          StandardErrorPath = "/tmp/wallpaper-set.log";
        };
      };
    } else {};

    # macOS System Defaults configuration
    system.defaults = {
      WindowManager = {
        # Click wallpaper to show desktop -> Only in Stage Manager
        EnableStandardClickToShowDesktop = false;
        
        # Tiled windows have margins -> Unchecked
        EnableTiledWindowMargins = false;
      };

      # Dock settings
      dock = {
        autohide = true;
        largesize = 128;
        mineffect = "genie";  # Default minimize effect
        orientation = "bottom";  # Default position
        show-recents = false;  # Commonly desired setting
      };

      # Control Center settings
      controlcenter = {
        BatteryShowPercentage = false;  # Hide battery percentage
        Sound = true;      # Sound control visible
        Bluetooth = true;  # Bluetooth control visible
        AirDrop = false;   # AirDrop hidden
        Display = false;   # Display brightness hidden
        NowPlaying = true; # Now Playing visible
      };

      # Menu bar clock
      menuExtraClock = {
        Show24Hour = false;  # 12-hour format
        ShowAMPM = true;
        ShowDate = 1;  # Show date
        ShowDayOfWeek = true;
        ShowSeconds = false;
      };

      # Global macOS settings
      NSGlobalDomain = {
        # Dark mode
        AppleInterfaceStyle = "Dark";
        
        # Keyboard settings
        ApplePressAndHoldEnabled = false;  # Disable press-and-hold for keys
        InitialKeyRepeat = 25;  # Delay until key repeat starts
        KeyRepeat = 2;  # Fast key repeat rate
        
        # Text input settings
        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticSpellingCorrectionEnabled = false;
        NSAutomaticDashSubstitutionEnabled = true;
        NSAutomaticPeriodSubstitutionEnabled = true;
        NSAutomaticQuoteSubstitutionEnabled = true;
        
        # UI preferences
        AppleEnableSwipeNavigateWithScrolls = true;
        AppleShowScrollBars = "Automatic";
        
        # Full keyboard navigation
        AppleKeyboardUIMode = 3;
      };

      # Custom user preferences for settings not exposed by nix-darwin
      CustomUserPreferences = {
        NSGlobalDomain = {
          # Show menu bar in fullscreen mode (useful for MacBook Pro with notch)
          AppleMenuBarVisibleInFullscreen = 1;
        };
      };

      # Trackpad settings
      trackpad = {
        Clicking = true;  # Tap to click enabled
        TrackpadRightClick = true;  # Two-finger right-click
      };
    };
  };
}
