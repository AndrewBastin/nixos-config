# Evaluates to true, or throws. Run from the repo root:
#   nix eval --impure --expr 'import ./modules/andrew-shell/voice-typing-keys-test.nix { lib = (builtins.getFlake (toString ./.)).inputs.nixpkgs.lib; }'
{ lib }:
let k = import ./voice-typing-keys.nix { inherit lib; };
in
assert k.hexSetting "ALT+space" == "option+space";
assert k.hexSetting "CTRL+ALT+v" == "control+option+v";
assert k.hexSetting "LOGO+SHIFT+d" == "shift+command+d";
assert k.hyprBind "dictation" "ALT+space" == ''hl.bind("ALT + space", hl.dsp.global("anomaly.hex:dictation"))'';
assert k.hyprBind "paste-last" "CTRL+ALT+v" == ''hl.bind("CTRL + ALT + v", hl.dsp.global("anomaly.hex:paste-last"))'';
assert k.hyprBind "dictation" "LOGO+space" == ''hl.bind("SUPER + space", hl.dsp.global("anomaly.hex:dictation"))'';
# Modifiers in Hex's order, a single-character key lowercase, F-keys uppercase.
assert k.hyprBind "paste-last" "ALT+CTRL+v" == ''hl.bind("CTRL + ALT + v", hl.dsp.global("anomaly.hex:paste-last"))'';
assert k.hyprBind "dictation" "LOGO+SHIFT+f23" == ''hl.bind("SHIFT + SUPER + F23", hl.dsp.global("anomaly.hex:dictation"))'';
assert k.hyprBind "dictation" "CTRL+V" == ''hl.bind("CTRL + v", hl.dsp.global("anomaly.hex:dictation"))'';
assert !(builtins.tryEval (k.hexSetting "SUPER+space")).success;
true
