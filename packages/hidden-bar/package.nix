{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
  nix-update-script,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "hidden-bar";
  version = "1.13.4";

  src = fetchurl {
    url = "https://github.com/consolelabs/hidden/releases/download/v${finalAttrs.version}/Hidden-Bar-v${finalAttrs.version}-macos.zip";
    hash = "sha256-OurL6s3MUrYJXaYITRx/fE3y4MbQlCH/PrvAtHF8fQk=";
  };

  sourceRoot = ".";

  nativeBuildInputs = [ unzip ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/Applications
    mv "Hidden Bar.app" $out/Applications

    runHook postInstall
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Ultra-light MacOS utility that helps hide menu bar icons";
    homepage = "https://github.com/consolelabs/hidden";
    changelog = "https://github.com/consolelabs/hidden/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ _4evy ];
    platforms = lib.platforms.darwin;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
})
