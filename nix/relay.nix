# TractorBeam relay server.
{ lib
, rustPlatform
, pkg-config
, openssl
, gitHash ? null
, src ? ../.
}:

let
  workspace = lib.importTOML ../Cargo.toml;
  version = workspace.workspace.package.version;
in
rustPlatform.buildRustPackage {
  pname = "tractor-beam-relay";
  inherit version;

  inherit src;
  cargoLock.lockFile = src + "/Cargo.lock";

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ openssl ];

  cargoBuildFlags = [ "-p" "tractor-beam-relay" ];

  env = lib.optionalAttrs (gitHash != null) {
    TRACTOR_BEAM_GIT_HASH = gitHash;
  };

  doCheck = false;

  meta = {
    description = "TractorBeam relay server";
    inherit (workspace.workspace.package) license;
    mainProgram = "tractor-beam-relay";
    platforms = lib.platforms.unix;
  };
}
