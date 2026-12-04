{
  options = { lib, ... }: {
    andrew-shell = {
      monitorRules = lib.mkOption {
        type = lib.types.listOf (lib.types.attrsOf lib.types.anything);
        default = [ { output = ""; mode = "preferred"; position = "auto"; scale = 1; } ];
        description = "Monitor layout, one `hl.monitor` table each (output, mode, position, scale, ...). Follows https://wiki.hypr.land/Configuring/Monitors/";
      };

      wallpaper = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Sets the wallpaper. If set to null (default) it will render a blank black background";
      };

      use-unstable-hyprland = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "If enabled, uses hyprland (and hyprland plugins) provided by nixpkgs-unstable, else uses the defined nixpkgs one";
      };

      patches = {
        vmwgfx-workaround = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "If enabled, applies a patch to Hyprland to work around dmabuf validation issues with the vmwgfx driver (VMware VMs)";
        };
      };

      vm-mode = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable VM mode - a mode optimised for VMs: bottom bar, minimal status components, auto-login without display manager";
      };

      experimentalNewBar = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Experimental: run the Rune-rendered bar (rune-bar/) instead of Quickshell and SwayNC. It is also the notification daemon.";
      };

      voiceTyping = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Voice typing with Hex (local dictation): installed, started with the session, and bound to the shortcuts below.";
        };
        shortcut = lib.mkOption {
          type = lib.types.str;
          default = "ALT+space";
          description = "Hold to dictate. Hex's trigger format: CTRL/ALT/SHIFT/LOGO, then an xkb key name, joined by `+`, e.g. \"LOGO+space\".";
        };
        pasteLastShortcut = lib.mkOption {
          type = lib.types.str;
          default = "CTRL+ALT+v";
          description = "Paste the last dictation again. Same format as `shortcut`.";
        };
      };

      extraKeybinds = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional Hyprland keybinds appended to the defaults. Each entry is a Lua statement, e.g. `hl.bind(\"SUPER + C\", hl.dsp.exec_cmd(\"emacs\"))`.";
      };
    };
  };

  nixos = { pkgs, pkgs-unstable, universalConfig ? {}, ... }: {
    programs.hyprland = let
      hyprlandPkgs = if universalConfig.andrew-shell.use-unstable-hyprland then pkgs-unstable else pkgs;
      patches = pkgs.lib.optional universalConfig.andrew-shell.patches.vmwgfx-workaround ./vmwgfx-dmabuf-workaround.patch;
      # Pinned to the version the patches were reviewed against: a Hyprland bump fails eval until
      # someone checks each patch is still needed (fixed upstream?) and still correct, then updates this string.
      hyprlandPackage = hyprlandPkgs.hyprland.overrideAttrs (oldAttrs:
        pkgs.lib.throwIfNot (oldAttrs.version == "0.57.2") ''
          Hyprland is now ${oldAttrs.version}; review the patches in modules/andrew-shell
          (drop them if fixed upstream), then bump the pinned version in modules/andrew-shell/default.nix.
        '' {
          patches = (oldAttrs.patches or []) ++ patches;
        });
    in 
      {
        enable = true;
        package = hyprlandPackage;
        portalPackage = hyprlandPkgs.xdg-desktop-portal-hyprland;
      };

    # Display manager configuration - use Ly normally, greetd auto-login in VM mode
    services.displayManager.ly = pkgs.lib.mkIf (!(universalConfig.andrew-shell.vm-mode or false)) {
      enable = true;
      settings = {
        session_log = ".local/state/ly-session.log";
        hide_version_string = true;
      };
    };

    # Auto-login via greetd in VM mode
    services.greetd = pkgs.lib.mkIf (universalConfig.andrew-shell.vm-mode or false) {
      enable = true;
      settings = {
        default_session = {
          command = "Hyprland";
          user = "andrew";
        };
      };
    };

    # Secret Service (org.freedesktop.secrets) via GNOME Keyring. The Ly and
    # greetd modules pick up `enableGnomeKeyring` from this option, so the
    # keyring is unlocked with the login password at login. SSH stays on
    # gpg-agent (programs.gnupg.agent.enableSSHSupport above).
    services.gnome.gnome-keyring.enable = true;

    # We need upower daemon for battery info (not needed in VM mode)
    services.upower.enable = !(universalConfig.andrew-shell.vm-mode or false);

    # used by Thunar and Ristretto for thumbnail generation
    services.tumbler.enable = true;

    environment.systemPackages = with pkgs; [
      blueman         # Bluetooth management
    ] ++ pkgs.lib.optionals (!(universalConfig.andrew-shell.experimentalNewBar or false)) [
      # Quickshell's notifications; the new bar is its own notification daemon.
      swaynotificationcenter
    ];

    programs.thunar = {
      enable = true;
      plugins = with pkgs; [
        thunar-volman
      ];
    };

    # Service allows auto mounting of removable media devices.
    services.udisks2.enable = true;

    # GVFS provides the volume monitor backend Thunar uses to detect and
    # display removable media (USB drives, etc.) in its sidebar.
    services.gvfs.enable = true;

    # Stuff related to GPG Agent
    programs.mtr.enable = true;

    programs.gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
    };

    # Hint to Electron apps to use Wayland
    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";
    } // pkgs.lib.optionalAttrs (universalConfig.andrew-shell.vm-mode or false) {
      ANDREW_SHELL_VM_MODE = "1";
    };
  };

  imports = [
    ../fonts
    ./librepods
  ];

  home = { config, pkgs, pkgs-unstable, lib, inputs, universalConfig ? {}, ... }:
    let
      fontName = universalConfig.fonts.monospace.name;
      voiceTyping = universalConfig.andrew-shell.voiceTyping;
      voiceKeys = import ./voice-typing-keys.nix { inherit lib; };
      rofi-pass-wayland = pkgs.callPackage ../../packages/rofi-pass-wayland/package.nix {};
    in
    {
    imports = [
      inputs.zen-browser.homeModules.beta
      inputs.stochos.homeModules.stochos
      inputs.hex.homeManagerModules.hex

      ./shell
      (import ./lock.nix { fontFamily = fontName; })
    ];

    # They need to be present here so they show up in the app opening view
    home.packages = with pkgs; [
      ristretto           # Image viewer

      pavucontrol         # Volume and Audio Control

      kitty
      wl-clipboard        # Needed for copy pasting to work on various apps

      rofi
      rofimoji

      gnome-clocks        # Clock app

      (
        pass-wayland.withExtensions (exts: with exts; [
          pass-otp
          pass-update
        ])
      )
      rofi-pass-wayland
    ];

    programs.zen-browser = {
      enable = true;
      # WebGPU is off by default on Linux; Vulkan drivers are there, so turn it on.
      policies.Preferences."dom.webgpu.enabled" = { Value = true; Status = "default"; };
    };

    # Voice typing: Hex's settings window does the rest (hold or toggle, model, language).
    programs.hex = {
      enable = voiceTyping.enable;
      autostart = true;
      installModel = true;
      settings = {
        dictation_hotkey = voiceKeys.hexSetting voiceTyping.shortcut;
        paste_last_hotkey = voiceKeys.hexSetting voiceTyping.pasteLastShortcut;
      };
    };

      dconf.settings = {
        "org/gnome/desktop/interface" = {
          color-scheme = "prefer-dark";
          gtk-theme = "Adwaita-dark";
        };
      };

    home.pointerCursor = {
      enable = true;
      gtk.enable = true;
      size = 24;
      package = pkgs.vanilla-dmz;
      name = "DMZ-Black";
    };

    gtk = {
      enable = true;

      iconTheme = {
        package = pkgs.adwaita-icon-theme;
        name = "Adwaita";
      };

      theme = {
        name = "Adwaita-dark";
        package = pkgs.gnome-themes-extra;
      };

      # HM 26.05 changed the `gtk4.theme` default from `config.gtk.theme` to null.
      # Keep the legacy behaviour (apply our GTK3 theme to GTK4 too) explicitly.
      gtk4.theme = config.gtk.theme;
    };

    qt = {
      enable = true;
      platformTheme.name = "adwaita";
      style.name = "adwaita-dark";
    };

    # Wallpaper via the hyprpaper module. It renders the (block-form) config for
    # us, so we don't have to track hyprpaper's config syntax by hand, and runs it
    # as a systemd user service bound to graphical-session.target. The service is
    # gated on `ConditionEnvironment=WAYLAND_DISPLAY` and has `Restart=always`,
    # which avoids the start-before-Hyprland-is-ready race that previously pushed
    # us to launch it via exec-once. An empty `monitor` is the all-outputs wildcard.
    # The module also restarts it on config change (X-Restart-Triggers), so no
    # manual reload hook is needed.
    services.hyprpaper = lib.mkIf (universalConfig.andrew-shell.wallpaper != null) {
      enable = true;
      settings = {
        # Don't render Hyprland's rotating splash text (e.g. "Check out
        # quickshell!") on top of the wallpaper. Defaults to on in hyprpaper.
        splash = false;

        preload = [ "${universalConfig.andrew-shell.wallpaper}" ];
        wallpaper = [
          {
            monitor = "";
            path = "${universalConfig.andrew-shell.wallpaper}";
          }
        ];
      };
    };

    # Secret Service is provided by GNOME Keyring at the NixOS level
    # (services.gnome.gnome-keyring.enable in the nixos section above).
    # pass stays installed for manual use via rofi-pass / the pass CLI.
    #
    # PAM only starts the daemon as `--daemonize --login`: it holds the login
    # password but runs no components and exits after 120s unless something runs
    # `gnome-keyring-daemon --start` to finish initialising it. Under GNOME that's
    # the XDG autostart entry, but xdg-desktop-autostart.target never activates
    # under Hyprland, so the daemon timed out and the next D-Bus request for
    # org.freedesktop.secrets activated a fresh, password-less one (unlock prompt).
    # This unit is that missing `--start`: it hands off to the PAM daemon over
    # $XDG_RUNTIME_DIR/keyring/control rather than starting a second one.
    #
    # No "ssh" component (the module default would start it): SSH is on gpg-agent
    # and gcr-ssh-agent runs separately, so it'd only fight over SSH_AUTH_SOCK.
    services.gnome-keyring = {
      enable = true;
      components = [ "secrets" "pkcs11" ];
    };

    # stochos: keyboard-driven mouse grid overlay for Wayland
    programs.stochos = {
      enable = true;
      # Upstream package.nix only lists wayland + libx11 in buildInputs, so the
      # binary fails to link against libxkbcommon (ld: cannot find -lxkbcommon).
      # Add it back here, plus an rpath entry so it resolves at runtime too.
      package = inputs.stochos.packages.${pkgs.stdenv.hostPlatform.system}.stochos.overrideAttrs (old: {
        buildInputs = (old.buildInputs or []) ++ [ pkgs.libxkbcommon ];
        postFixup = (old.postFixup or "") + ''
          patchelf $out/bin/stochos --add-rpath ${lib.makeLibraryPath [ pkgs.libxkbcommon ]}
        '';
      });
      settings = {
        grid = {
          # Clean QWERTY row: 10x10 grid, keys map spatially left-to-right
          hints = ["q" "w" "e" "r" "t" "y" "u" "i" "o" "p"];
          sub_hints = ["q" "w" "e" "r" "t" "y" "u" "i" "o" "p" "a" "s" "d" "f" "g" "h" "j" "k" "l" ";" "z" "x" "c" "v" "b"];
          sub_cols = 5;
        };
      };
    };

    wayland.windowManager.hyprland = let
      hyprlandPkgs = if universalConfig.andrew-shell.use-unstable-hyprland then pkgs-unstable else pkgs;
      toLua = lib.generators.toLua { };
      exec = cmd: "hl.dsp.exec_cmd(${toLua cmd})";
      isVmMode = universalConfig.andrew-shell.vm-mode or false;

      quickmenu = pkgs.callPackage ./quickmenu.nix { fontFamily = fontName; };
      app_runner = ''${lib.getExe pkgs.rofi} -show combi -modes combi -combi-modes "window,drun,run" -show-icons'';
      screenshot = "${lib.getExe pkgs.hyprshot} -m region --clipboard-only";
      password-manager = lib.getExe rofi-pass-wayland;
      emoji-picker = lib.getExe pkgs.rofimoji;

      wpctl = "${pkgs.wireplumber}/bin/wpctl";
      brightnessctl = lib.getExe pkgs.brightnessctl;
      playerctl = lib.getExe pkgs.playerctl;
    in {
      enable = true;

      # Hyprland's config is Lua now (hyprsplit, below, is a Lua library and needs it).
      configType = "lua";

      # Setting this to null will make it so the packages gets sourced from the NixOS module
      package = null;
      portalPackage = null;

      # hyprsplit's C++ plugin is deprecated upstream and doesn't build on Hyprland >= 0.56;
      # it's a Lua library now. nixpkgs' hyprlandPlugins.hyprsplit still fetches the repo,
      # so take init.lua from its src. Lands at hypr/hyprsplit/init.lua for require("hyprsplit").
      extraLuaFiles."hyprsplit/init" = let
        hyprsplit = hyprlandPkgs.hyprlandPlugins.hyprsplit;
      in {
        autoLoad = false;
        # Pinned to the version the patch was reviewed against: a hyprsplit bump fails eval until
        # someone checks the patch is still needed (shezdy/hyprsplit#93 fixed?), then updates this string.
        content = lib.throwIfNot (hyprsplit.version == "0.54.3-unstable-2026-06-11") ''
          hyprsplit is now ${hyprsplit.version}; review modules/andrew-shell/hyprsplit-back-and-forth.patch
          (drop it if fixed upstream), then bump the pinned version in modules/andrew-shell/default.nix.
        '' (pkgs.runCommand "hyprsplit-init.lua" { } ''
          cp ${hyprsplit.src}/init.lua init.lua
          patch -p1 < ${./hyprsplit-back-and-forth.patch}
          cp init.lua $out
        '');
      };

      extraConfig = ''
        ${lib.concatMapStrings (m: "hl.monitor(${toLua m})\n") universalConfig.andrew-shell.monitorRules}
        -- hyprpaper is launched by its systemd user service (services.hyprpaper), not here.

        local hs = require("hyprsplit")
        hs.config({ num_workspaces = 10 })

        hl.config({
          general = {
            gaps_in = 0,
            gaps_out = 0,
            border_size = 1,
            col = {
              active_border = { colors = { "rgba(33ccffee)", "rgba(00ff99ee)" }, angle = 45 },
              inactive_border = "rgba(595959aa)",
            },
            resize_on_border = false,
            allow_tearing = false,
            layout = "dwindle",
          },

          decoration = {
            rounding = 10,
            active_opacity = 1.0,
            inactive_opacity = 1.0,
            shadow = {
              enabled = true,
              range = 4,
              render_power = 3,
              color = 0xee1a1a1a,
            },
            blur = {
              enabled = true,
              size = 3,
              passes = 1,
              vibrancy = 0.1696,
            },
          },

          animations = { enabled = true },

          -- https://wiki.hypr.land/Configuring/Dwindle-Layout/
          -- Pseudo-tiling is the `pseudo` dispatcher (SUPER + P below).
          dwindle = { preserve_split = true },

          -- https://wiki.hypr.land/Configuring/Master-Layout/
          master = { new_status = "master" },

          misc = {
            force_default_wallpaper = 0,
            disable_hyprland_logo = true,
          },

          input = {
            touchpad = { natural_scroll = true },
          },

          xwayland = { force_zero_scaling = true },
        })

        hl.curve("easeOutQuint",   { type = "bezier", points = { { 0.23, 1 },    { 0.32, 1 } } })
        hl.curve("easeInOutCubic", { type = "bezier", points = { { 0.65, 0.05 }, { 0.36, 1 } } })
        hl.curve("linear",         { type = "bezier", points = { { 0, 0 },       { 1, 1 } } })
        hl.curve("almostLinear",   { type = "bezier", points = { { 0.5, 0.5 },   { 0.75, 1.0 } } })
        hl.curve("quick",          { type = "bezier", points = { { 0.15, 0 },    { 0.1, 1 } } })

        hl.animation({ leaf = "global",        enabled = true, speed = 10,   bezier = "default" })
        hl.animation({ leaf = "border",        enabled = true, speed = 5.39, bezier = "easeOutQuint" })
        hl.animation({ leaf = "windows",       enabled = true, speed = 4.79, bezier = "easeOutQuint" })
        hl.animation({ leaf = "windowsIn",     enabled = true, speed = 4.1,  bezier = "easeOutQuint", style = "popin 87%" })
        hl.animation({ leaf = "windowsOut",    enabled = true, speed = 1.49, bezier = "linear",       style = "popin 87%" })
        hl.animation({ leaf = "fadeIn",        enabled = true, speed = 1.73, bezier = "almostLinear" })
        hl.animation({ leaf = "fadeOut",       enabled = true, speed = 1.46, bezier = "almostLinear" })
        hl.animation({ leaf = "fade",          enabled = true, speed = 3.03, bezier = "quick" })
        hl.animation({ leaf = "layers",        enabled = true, speed = 3.81, bezier = "easeOutQuint" })
        hl.animation({ leaf = "layersIn",      enabled = true, speed = 4,    bezier = "easeOutQuint", style = "fade" })
        hl.animation({ leaf = "layersOut",     enabled = true, speed = 1.5,  bezier = "linear",       style = "fade" })
        hl.animation({ leaf = "fadeLayersIn",  enabled = true, speed = 1.79, bezier = "almostLinear" })
        hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.39, bezier = "almostLinear" })
        hl.animation({ leaf = "workspaces",    enabled = true, speed = 1.94, bezier = "almostLinear", style = "fade" })
        hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 1.21, bezier = "almostLinear", style = "fade" })
        hl.animation({ leaf = "workspacesOut", enabled = true, speed = 1.94, bezier = "almostLinear", style = "fade" })

        -- "Smart gaps" / "No gaps when only"
        hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
        hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
        hl.window_rule({ name = "no-gaps-wtv1", match = { float = false, workspace = "w[tv1]" }, border_size = 0, rounding = 0 })
        hl.window_rule({ name = "no-gaps-f1",   match = { float = false, workspace = "f[1]" },   border_size = 0, rounding = 0 })

        -- Ignore maximize requests from apps
        hl.window_rule({ name = "suppress-maximize-events", match = { class = ".*" }, suppress_event = "maximize" })

        -- Fix some dragging issues with XWayland
        hl.window_rule({
          name = "fix-xwayland-drags",
          match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
          no_focus = true,
        })

        local mod = "SUPER"

        -- TODO: Power shortcuts
        hl.bind(mod .. " + T", ${exec (lib.getExe pkgs.kitty)})
        hl.bind(mod .. " + Q", hl.dsp.window.close())
        hl.bind(mod .. " + M", ${exec quickmenu.power})
        hl.bind(mod .. " + E", ${exec (lib.getExe pkgs.thunar)})
        -- TODO: This should be Zen by default
        hl.bind(mod .. " + F", ${exec "zen-beta"})
        hl.bind(mod .. " + D", ${exec "stochos"})
        hl.bind(mod .. " + V", hl.dsp.window.float({ action = "toggle" }))
        hl.bind(mod .. " + R", ${exec app_runner})
        hl.bind(mod .. " + P", hl.dsp.window.pseudo())
        hl.bind(mod .. " + J", hl.dsp.layout("togglesplit"))

        hl.bind(mod .. " + SHIFT + left",  hl.dsp.window.move({ monitor = "l" }))
        hl.bind(mod .. " + SHIFT + right", hl.dsp.window.move({ monitor = "r" }))
        hl.bind(mod .. " + SHIFT + H",     hl.dsp.window.move({ monitor = "l" }))
        hl.bind(mod .. " + SHIFT + L",     hl.dsp.window.move({ monitor = "r" }))

        -- Per-monitor workspaces (hyprsplit); 10 is on key 0.
        for i = 1, 10 do
          local key = i % 10
          hl.bind(mod .. " + " .. key,           hs.dsp.focus({ workspace = i }))
          hl.bind(mod .. " + SHIFT + " .. key,   hs.dsp.window.move({ workspace = i }))
        end

        -- Moves the windows in invalid workspaces into the existing one, useful when unplugging monitors
        hl.bind(mod .. " + SHIFT + G", hs.dsp.grab_rogue_windows())

        -- Swaps workspaces between monitors
        -- hl.bind(mod .. " + SHIFT + D", hs.dsp.workspace.swap_monitors({ monitor1 = "current", monitor2 = "+1" }))

        hl.bind(mod .. " + SHIFT + P", ${exec screenshot})
        hl.bind(mod .. " + SHIFT + C", ${exec password-manager})
        hl.bind(mod .. " + SHIFT + E", ${exec emoji-picker})

        -- Example special workspace (scratchpad)
        hl.bind(mod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
        hl.bind(mod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

        hl.bind(mod .. " + left",  hl.dsp.focus({ direction = "left" }))
        hl.bind(mod .. " + right", hl.dsp.focus({ direction = "right" }))
        hl.bind(mod .. " + H",     hl.dsp.focus({ direction = "left" }))
        hl.bind(mod .. " + L",     hl.dsp.focus({ direction = "right" }))

        ${lib.optionalString (!isVmMode) ''hl.bind(mod .. " + B", ${exec quickmenu.bluetooth})''}
        ${lib.optionalString voiceTyping.enable ''
          ${voiceKeys.hyprBind "dictation" voiceTyping.shortcut}
          ${voiceKeys.hyprBind "paste-last" voiceTyping.pasteLastShortcut}
        ''}
        ${lib.concatLines universalConfig.andrew-shell.extraKeybinds}

        hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
        hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

        local locked_repeat = { locked = true, repeating = true }
        hl.bind("XF86AudioRaiseVolume",  ${exec "${wpctl} set-volume @DEFAULT_AUDIO_SINK@ 5%+"}, locked_repeat)
        hl.bind("XF86AudioLowerVolume",  ${exec "${wpctl} set-volume @DEFAULT_AUDIO_SINK@ 5%-"}, locked_repeat)
        hl.bind("XF86AudioMute",         ${exec "${wpctl} set-mute @DEFAULT_AUDIO_SINK@ toggle"}, locked_repeat)
        hl.bind("XF86AudioMicMute",      ${exec "${wpctl} set-mute @DEFAULT_AUDIO_SOURCE@ toggle"}, locked_repeat)
        hl.bind("XF86MonBrightnessUp",   ${exec "${brightnessctl} s 10%+"}, locked_repeat)
        hl.bind("XF86MonBrightnessDown", ${exec "${brightnessctl} s 10%-"}, locked_repeat)

        local locked = { locked = true }
        hl.bind("XF86AudioNext",  ${exec "${playerctl} next"}, locked)
        hl.bind("XF86AudioPause", ${exec "${playerctl} play-pause"}, locked)
        hl.bind("XF86AudioPlay",  ${exec "${playerctl} play-pause"}, locked)
        hl.bind("XF86AudioPrev",  ${exec "${playerctl} previous"}, locked)

        -- Additional binds for keyboards that don't have media control buttons
        hl.bind(mod .. " + bracketright",         ${exec "${playerctl} previous"}, locked)
        hl.bind(mod .. " + bracketleft",          ${exec "${playerctl} next"}, locked)
        hl.bind(mod .. " + SHIFT + bracketright", ${exec "${playerctl} play-pause"}, locked)
      '';
    };
  };
}
