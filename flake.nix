{
  description = "Andrew's NixOS config flake";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-26.11/nixexprs.tar.zst";
    nixpkgs-unstable.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    flake-utils.url = "github:numtide/flake-utils";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim.url = "github:nix-community/nixvim";

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    llm-agents.url = "github:numtide/llm-agents.nix";

    mac-app-util = {
      url = "github:hraban/mac-app-util";

      # Needed due to SBCL dependency having a crash on macOS 27
      # Reconsider this when NixOS 26.11 is cut
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    naersk = {
      url = "github:nix-community/naersk";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stochos.url = "github:museslabs/stochos";

    # Voice typing (Hex). Its Rust needs a newer rustc than stable nixpkgs has.
    hex = {
      url = "github:anomalyco/hex";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.home-manager.follows = "home-manager";
    };

    # Deliberately not following nixpkgs: paseo is a buildNpmPackage with a
    # pinned npmDepsHash computed against its own nixpkgs, and fetchNpmDeps can
    # hash the same lockfile differently across revisions.
    paseo.url = "github:getpaseo/paseo";

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    determinate = {
      url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    emacs-overlay = {
      url = "github:nix-community/emacs-overlay";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    app-manager = {
      url = "github:kem-a/AppManager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixvim, nixpkgs-unstable, nix-darwin, flake-utils, home-manager, ... }@inputs:
    let
      lib = import ./lib.nix;


      platformSpecificStuff = flake-utils.lib.eachDefaultSystem (system:
        let
          pkgs= nixpkgs.legacyPackages.${system};
          pkgs-unstable = import nixpkgs-unstable {
            inherit system;
            overlays = [ inputs.emacs-overlay.overlays.default ];
          };
        in
          {
            packages =
              let
                packageDirs = builtins.attrNames
                  (nixpkgs.lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./packages));
                autoPackages = builtins.listToAttrs (map (name: {
                  inherit name;
                  value = pkgs.callPackage ./packages/${name}/package.nix {};
                }) packageDirs);
              in autoPackages // {
                # Needs zig_0_17, which stable nixpkgs lacks (Emacs builds it
                # from unstable too, so this matches what gets installed).
                ghostel = pkgs-unstable.callPackage ./packages/ghostel/package.nix {};

                nvim = import ./apps/nvim.nix {
                  nixvim = (import nixvim).legacyPackages."${system}";
                  pkgs = pkgs-unstable;
                };

                nvim-mini = import ./apps/nvim.nix {
                  nixvim = (import nixvim).legacyPackages."${system}";
                  noLSP = true;

                  pkgs = pkgs-unstable;
                };

                emacs = import ./apps/emacs {
                  pkgs = pkgs-unstable;
                };

                # Same derivation dev-essentials installs; exported so it can be
                # built and run without rebuilding a whole machine config.
                muru = pkgs.callPackage ./apps/muru {
                  pi = inputs.llm-agents.packages.${system}.pi;
                };
              } // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
                # Linux only (needs nixpkgs Chromium); also installed via dev-essentials.jsd.
                jsd = pkgs.callPackage ./apps/jsd {};
              };

            apps = {
              nvim = flake-utils.lib.mkApp {
                drv = self.packages.${system}.nvim;
                name = "nvim";
                exePath = "/bin/nvim";
              };
            };

            devShells.default = pkgs.mkShell {
              packages = with pkgs; [
                # Required for hyprland-icon-resolver development
                cargo
                rustc

                # Usually used on all of the NixOS/Darwin setups
                nh

                # Package management
                just
                nix-update
              ];
            };
          }
      );

      # Configurations for NixOS and Darwin machines
      osConfigs = {
        nixosConfigurations =
          let
            mkNixOSConfigFromMachineDef = lib.buildNixOSConfigFromMachineDef {
              inherit inputs home-manager nixpkgs-unstable;

              pkgs = nixpkgs;
            };

          in
            nixpkgs.lib.mapAttrs
              mkNixOSConfigFromMachineDef
              (lib.getNixOSMachines nixpkgs);

        darwinConfigurations =
          let
            mkDarwinConfigFromMachineDef = lib.buildDarwinConfigFromMachineDef {
              inherit nix-darwin nixpkgs-unstable home-manager inputs;
              
              flake = self;
            };
          in
            nixpkgs.lib.mapAttrs
              mkDarwinConfigFromMachineDef
              (lib.getDarwinMachines nixpkgs);
      };
    in
      platformSpecificStuff // osConfigs;
}
