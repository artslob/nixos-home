# Plannotator: browser UI to review Claude Code plans, diffs and documents
# (https://github.com/backnotprop/plannotator). Not in nixpkgs.
#
# Packages the prebuilt Bun-compiled release binary, the same way
# sadjow/claude-code-nix packages Claude Code's native binary. Upstream's
# install.sh is not used: its binary can't run unpatched on NixOS, and it also
# writes into other agents' configs (~/.codex etc.).
#
# The Claude Code plugin (hooks that call `plannotator` from PATH) is installed
# with the claude CLI, see the bump steps below. The /plannotator-* skills come
# from `passthru.skills` and are linked by home/common/plannotator.nix.
#
# To bump the version:
#   1. Set `version` below.
#   2. Set `sha256` to the value in the release's plannotator-linux-x64.sha256:
#      curl -fsSL https://github.com/backnotprop/plannotator/releases/download/vX.Y.Z/plannotator-linux-x64.sha256
#   3. Set the skills `hash` to `lib.fakeHash`, run
#      `nix build .#nixosConfigurations.loq.pkgs.plannotator.skills --no-link`
#      and copy the hash from the error.
#   4. Rebuild the system.
#   5. Update the Claude Code plugin to the same version:
#      claude plugin marketplace update plannotator
#      claude plugin update plannotator@plannotator --scope user
{
  lib,
  stdenv,
  fetchurl,
  fetchFromGitHub,
  makeBinaryWrapper,
  autoPatchelfHook,
}:

let
  version = "0.29.8";

  binary = fetchurl {
    url = "https://github.com/backnotprop/plannotator/releases/download/v${version}/plannotator-linux-x64";
    sha256 = "9f31c6986319f8d70ccdd41cb4f6105a8c1dc240b3467285d0c67ae628e293f2";
  };

  # Skills from the same tag as the binary (what install.sh copies to ~/.claude/skills).
  skills = fetchFromGitHub {
    owner = "backnotprop";
    repo = "plannotator";
    rev = "v${version}";
    sparseCheckout = [ "apps/skills" ];
    hash = "sha256-YyH5OFH7OmP1mWmoRy36gFpu058FP3Eu2mKjUC4xOJ8=";
  };
in
stdenv.mkDerivation {
  pname = "plannotator";
  inherit version;

  dontUnpack = true;
  # Stripping corrupts the embedded Bun payload.
  dontStrip = true;

  nativeBuildInputs = [
    makeBinaryWrapper
    autoPatchelfHook
  ];

  # PLANNOTATOR_UPDATE_CHECK=0: no update notices and no "Update now" button.
  # That button runs install.sh, which would put a second copy in ~/.local/bin.
  installPhase = ''
    runHook preInstall
    install -Dm755 ${binary} $out/libexec/plannotator
    makeBinaryWrapper $out/libexec/plannotator $out/bin/plannotator \
      --set-default PLANNOTATOR_UPDATE_CHECK 0
    runHook postInstall
  '';

  passthru = { inherit skills; };

  meta = {
    description = "Browser UI to review and annotate AI coding agent plans, diffs and documents";
    homepage = "https://github.com/backnotprop/plannotator";
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
    mainProgram = "plannotator";
  };
}
