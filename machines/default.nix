let
  # Every Syncthing device in the mesh, by name. Machines pick the peers they
  # want out of this with `inherit`, and never list themselves — Syncthing
  # knows its own identity.
  #
  # Addresses are static Tailscale IPs because the mesh runs with every
  # discovery mechanism disabled (see ../modules/syncthing), so a peer with no
  # address is a peer that is never dialed. A machine's ID comes from its own
  # Syncthing → Actions → Show ID after its first deploy; the hub half of each
  # pairing lives in ~/serie/containers/syncthing.nix.
  syncthingDevices = {
    serie = {
      id = "O2JGCFL-XXYT5P5-VNF2G2E-B4XVRKJ-XRXBK5S-NTYIGK2-FA7SXMH-3WLROQB";
      addresses = [ "tcp://100.109.70.82:22000" ];
    };

    fern = {
      id = "7YIIAWR-EXMJHKC-JTN5ZD7-QUW4L24-B6BFOZS-JN7LQTH-UZAEUPN-4CPQ4AQ";
      addresses = [ "tcp://100.100.128.123:22000" ];
    };

    winry = {
      id = "WYUNEF3-N4DIVEP-6R7B6OG-34ZCKYK-S6MWPNT-VC4LAYT-F6H3NZE-LAZJYAZ";
      addresses = [ "tcp://100.107.146.67:22000" ];
    };

    suika = {
      id = "E7MG2ZL-CBLPJIJ-D5BUTZD-XN6WRVI-TBYVA5F-CYW2PUT-DAZGFCG-66TQGQ3";
      addresses = [ "tcp://100.95.96.80:22000" ];
    };
  };

  # Machines take this list minus themselves; folders stay spelled out per
  # machine below. Syncthing authorization is mutual, so a peer only actually
  # connects once it lists this machine back 
in
{
  uwu = {
    system = "aarch64-darwin";
    stateVersion = 6;
    homeStateVersion = "24.11";

    modules = [ 
      ../modules/dev-essentials
      ../modules/mac-essentials
      ./uwu/modules/homebrew.nix
      ./uwu/modules/system-defaults.nix
      ./uwu/modules/machine-home.nix
    ];

    config = {
      mac-essentials.macUsesDeterminateNix = true;
    };

    darwin = {
      modules = [
        ./uwu/configuration.nix
      ];
    };
  };

  winry = {
    system = "aarch64-darwin";
    stateVersion = 6;
    homeStateVersion = "24.11";

    modules = [ 
      ../modules/dev-essentials
      ../modules/mac-essentials
      ./winry/modules/homebrew.nix
      ./winry/modules/machine-home.nix
      ../modules/tailscale
      ../modules/syncthing
    ];

    config = {
      mac-essentials = {
        wallpaper = ./winry/wallpaper.png;
        macUsesDeterminateNix = true;
      };

      tailscale.ssh = true;
      tailscale.splitDnsDomains = [ "serie" ];

      syncthing = {
        devices = removeAttrs syncthingDevices [ "winry" ];

        folders.projects = {
          path = "~/Projects";
          devices = [ "fern" "serie" "suika" ];
        };
      };

      dev-essentials.emacs = true;

      # alt-Y opens Emacs (mirrors fern's SUPER + Y Hyprland bind).
      # `emacs-gui` opens the Emacs.app bundle via `open` so macOS treats it as a
      # real foreground GUI app (Dock icon, keyboard focus, aerospace-managed);
      # launching the raw binary directly does none of that. See apps/emacs.
      aerospace.extraKeybinds = {
        "alt-y" = "exec-and-forget /etc/profiles/per-user/andrew/bin/emacs-gui";
      };
    };

    darwin = {
      modules = [
        ./winry/configuration.nix
      ];
    };
  };

  winry-nixos = {
    system = "aarch64-linux";
    stateVersion = "25.11";
    homeStateVersion = "25.11";

    config = {
      kitty.fontSize = 10;

      dev-essentials.jsd = true;

      andrew-shell = {
        # VMWare Fusion on ARM Macs have an issue with their graphics driver not passing
        # some validations that Hyprland does on rendering out buffers from the GPU
        # making stuff like Kitty and Quickshell (in Andrew Shell) crash on start
        patches.vmwgfx-workaround = true;

        # Makes the UI nicer to be used in a VM
        vm-mode = true;

        monitorRules = [
          { output = ""; mode = "preferred"; position = "auto"; scale = 2.0; }
        ];
        wallpaper = ./fern/wallpaper.jpg;
      };
    };

    modules = [
      ../modules/nixos-essentials
      ../modules/dev-essentials
      ../modules/andrew-shell
    ];

    nixos = {
      hardwareConfiguration = import ./winry-nixos/modules/hardware-configuration.nix;

      modules = [
        ./winry-nixos/modules/configuration.nix
      ];
    };
  };

  fern = {
    system = "x86_64-linux";
    stateVersion = "25.11";
    homeStateVersion = "25.11";

    config = {
      kitty.fontSize = 11;

      tailscale.ssh = true;

      syncthing = {
        devices = removeAttrs syncthingDevices [ "fern" ];

        folders.projects = {
          path = "~/Projects";
          devices = [ "serie" "winry" "suika" ];
        };
      };

      andrew-shell = {
        monitorRules = [
          # Docked layout, left to right: S2725QS, U2724DE, built in (vertically centered)
          # S2725QS - 4K @ 1.5 scale = 2560x1440 logical
          { output = "desc:Dell Inc. DELL S2725QS DRDT364"; mode = "3840x2160@60"; position = "0x0"; scale = 1.5; }

          # Dell Monitor on office desk
          { output = "desc:Dell Inc. DELL U2724DE 3SBQ6P3"; mode = "2560x1440@120"; position = "2560x0"; scale = 1; }

          # Apple Studio Display - 5K @ 2 scale = 2560x1440 logical, left of built in
          { output = "desc:Apple Computer Inc StudioDisplay 0x1C52D25C"; mode = "5120x2880@60"; position = "2560x0"; scale = 2; }

          # Built in monitor - 1.6 scale = 1600x1000 logical
          { output = "eDP-1"; mode = "preferred"; position = "5120x220"; scale = 1.6; }
        ];
        
        wallpaper = ./fern/wallpaper.jpg;

        # The Rune bar (and its notifications) instead of Quickshell and SwayNC.
        experimentalNewBar = true;

        extraKeybinds = [
          ''hl.bind("SUPER + Y", hl.dsp.exec_cmd("emacs"))''
        ];
      };

      dev-essentials.emacs = true;
      dev-essentials.jsd = true;
    };

    modules = [
      ../modules/nixos-essentials
      ../modules/dev-essentials
      ../modules/andrew-shell
      ../modules/tailscale
      ../modules/syncthing
      ./fern/modules/fern-stuff.nix
    ];

    nixos = {
      hardwareConfiguration = import ./fern/hardware-configuration.nix;

      modules = [
        ./fern/configuration.nix
      ];
    };
  };

  suika = {
    system = "x86_64-linux";
    stateVersion = "26.05";
    homeStateVersion = "26.05";

    config = {
      kitty.fontSize = 11;

      tailscale.ssh = true;

      dev-essentials.claudeExecWrappers = true;

      syncthing = {
        devices = removeAttrs syncthingDevices [ "suika" ];

        folders.projects = {
          path = "~/Projects";
          devices = [ "serie" "fern" "winry" ];
        };
      };
    };

    modules = [
      ../modules/nixos-essentials
      ../modules/dev-essentials
      ../modules/tailscale
      ../modules/syncthing
      ./suika/modules/suika-stuff.nix
      ./suika/modules/github-runner.nix
    ];

    nixos = {
      hardwareConfiguration = import ./suika/hardware-configuration.nix;

      modules = [
        ./suika/configuration.nix
      ];
    };
  };
}
