{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  nix-update-script
}:

stdenvNoCC.mkDerivation {
  pname = "yazi-catppuccin-mocha";
  version = "0-unstable-2026-12-16";

  src = fetchFromGitHub {
    owner = "yazi-rs";
    repo = "flavors";
    rev = "4c8d7064eabd6b991218845c90e8cdd6b0092c85";
    hash = "sha256-RmFlZbveaR0Z1lBRtj6k2u/zH5M1yGnyyDXw/MRziI0=";
  };

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    cp -r catppuccin-mocha.yazi $out
    runHook postInstall
  '';

  passthru.updateScript = nix-update-script {
    extraArgs = [ "--version=branch" ];
  };

  meta = with lib; {
    description = "Catppuccin Mocha flavor for Yazi file manager";
    homepage = "https://github.com/yazi-rs/flavors";
    platforms = platforms.all;
  };
}
