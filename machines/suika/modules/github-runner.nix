# A self-hosted GitHub Actions runner (label `suika`) for deploy jobs that have to run on this machine: building
# images with Nix, importing them into k3s's containerd and applying manifests with kubectl.
#
# It runs as its own system user, `ci-runner`, never as andrew. Jobs keep their private files and state under
# /var/lib/ci-runner (root creates it once); the registration token sits there as `runner-token`, root 0600,
# read only when the runner registers.
#
# Its one root action is importing a Nix-built image into k3s's containerd, through a single sudo rule.
{
  nixos = { config, lib, pkgs, ... }:
  let
    # The same k3s binary on the runner's PATH and in the sudo rule: sudo matches the resolved path.
    k3s = config.services.k3s.package;
  in {
    users.groups.ci-runner = { };
    users.users.ci-runner = {
      isSystemUser = true;
      group = "ci-runner";
      # Reads the k3s kubeconfig (see services.k3s in suika-stuff.nix).
      extraGroups = [ "k3s" ];
      home = "/var/lib/ci-runner";
      createHome = true;
      homeMode = "0700";
    };

    # ponytail: a NOPASSWD rule for one command, not a root helper service; the argument is any store path, so the
    # runner can import any image it can build (it already controls what the cluster runs through kubectl).
    security.sudo.extraRules = [{
      users = [ "ci-runner" ];
      commands = [{
        command = "${k3s}/bin/k3s ctr images import /nix/store/*";
        options = [ "NOPASSWD" ];
      }];
    }];

    services.github-runners.suika = {
      enable = true;
      # Registered for the organisation; which repositories may use it is set in the org's runner group.
      url = "https://github.com/chibi-inc";
      tokenFile = "/var/lib/ci-runner/runner-token";
      name = "suika";
      extraLabels = [ "suika" ];
      replace = true;
      user = "ci-runner";
      group = "ci-runner";
      # kubectl comes with k3s. sudo is the setuid wrapper in /run/wrappers/bin, which jobs put on PATH.
      extraPackages = [ k3s ] ++ (with pkgs; [ nix git coreutils ]);
      serviceOverrides = {
        # sudo needs to gain privileges: the module's defaults forbid it. systemd also sets no_new_privs for a non-root
        # service whenever any of the sandbox options below is on, so they are all off; the runner still runs as
        # ci-runner, with one sudo rule.
        NoNewPrivileges = false;
        RestrictSUIDSGID = false;
        PrivateUsers = false;
        SystemCallFilter = lib.mkForce [ ];
        RestrictAddressFamilies = lib.mkForce [ ];
        RestrictNamespaces = false;
        PrivateDevices = false;
        ProtectClock = false;
        ProtectHostname = false;
        ProtectKernelTunables = false;
        ProtectKernelModules = false;
        ProtectKernelLogs = false;
        RestrictRealtime = false;
        LockPersonality = false;
        MemoryDenyWriteExecute = false;
        # sudo keeps its timestamps here; ProtectSystem=strict would leave it read-only.
        ReadWritePaths = [
          "/var/lib/ci-runner"
          "-/run/sudo"
        ];
        CapabilityBoundingSet = lib.mkForce [ "CAP_SETUID" "CAP_SETGID" "CAP_AUDIT_WRITE" "CAP_DAC_OVERRIDE" "CAP_CHOWN" "CAP_FOWNER" ];
        AmbientCapabilities = lib.mkForce [ ];
      };
    };
  };
}
