# The 32-bit Windows proxy hook shipped with the Linux client.
#
# The Linux client deploys this DLL as `winmm.dll` (plus `winmm_orig.dll`) into
# the game's Proton prefix, so it must be built for `i686-pc-windows-gnullvm`
# even on a Linux host. We do not use the stock `buildRustPackage` target
# plumbing here because that ties the build target to `stdenv.targetPlatform`;
# instead the build/install phases are overridden to drive cargo directly with
# the llvm-mingw linker from `.cargo/config.toml`.
{ lib
, rustPlatform
, llvm-mingw
, src ? ../.
}:

let
  workspace = lib.importTOML ../Cargo.toml;
  version = workspace.workspace.package.version;
in
rustPlatform.buildRustPackage {
  pname = "tractor-beam-native-hook";
  inherit version;

  inherit src;
  cargoLock.lockFile = src + "/Cargo.lock";

  # Provides `i686-w64-mingw32-clang` and `llvm-ar`, which `.cargo/config.toml`
  # selects as the linker/archiver for the gnullvm target.
  nativeBuildInputs = [ llvm-mingw ];

  doCheck = false;

  dontCargoBuild = true;
  dontCargoInstall = true;
  dontStrip = true;

  buildPhase = ''
    runHook preBuild
    cargo build --offline --release \
      -p tractor-beam-native-hook \
      --target i686-pc-windows-gnullvm
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 \
      target/i686-pc-windows-gnullvm/release/tractor_beam_native_hook.dll \
      $out/lib/tractor_beam_native_hook.dll
    runHook postInstall
  '';

  meta = {
    description = "TractorBeam 32-bit Windows proxy hook (winmm.dll)";
    inherit (workspace.workspace.package) license;
    platforms = [ "x86_64-linux" ];
  };
}
