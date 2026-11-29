{
  description = "TractorBeam — Isaac LAN/online co-op tunneling (client, relay, Windows hook)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, rust-overlay }:
    let
      # The project pins Rust 1.97.0 (rust-toolchain.toml) and needs the
      # `i686-pc-windows-gnullvm` target for the Windows proxy hook. nixpkgs'
      # own Rust moves independently, so we use rust-overlay to get the exact
      # toolchain.
      systems = [ "x86_64-linux" ];

      gitHash = self.shortRev or self.dirtyShortRev or null;

      lib = nixpkgs.lib;

      perSystem = system:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ rust-overlay.overlays.default ];
          };

          # Only the files the Rust build actually needs. Keeping this tight
          # means documentation edits do not invalidate the compiled packages.
          source = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./.cargo
              ./Cargo.toml
              ./Cargo.lock
              ./rust-toolchain.toml
              ./crates
            ];
          };

          toolchain = pkgs.rust-bin.stable."1.97.0".minimal.override {
            targets = [ "i686-pc-windows-gnullvm" ];
          };

          devToolchain = pkgs.rust-bin.stable."1.97.0".minimal.override {
            targets = [ "i686-pc-windows-gnullvm" ];
            extensions = [ "rustfmt" "clippy" ];
          };

          rustPlatform = pkgs.makeRustPlatform {
            rustc = toolchain;
            cargo = toolchain;
          };

          llvm-mingw = pkgs.callPackage ./nix/llvm-mingw.nix { };

          nativeHook = pkgs.callPackage ./nix/native-hook.nix {
            inherit rustPlatform llvm-mingw;
            src = source;
          };

          relay = pkgs.callPackage ./nix/relay.nix {
            inherit rustPlatform gitHash;
            src = source;
          };

          client = pkgs.callPackage ./nix/tractor-beam.nix {
            inherit rustPlatform nativeHook gitHash;
            src = source;
          };
        in
        {
          inherit pkgs toolchain llvm-mingw;

          packages = {
            tractor-beam = client;
            tractor-beam-relay = relay;
            tractor-beam-native-hook = nativeHook;
            default = client;
          };

          devShell = pkgs.mkShell {
            inputsFrom = [ client relay ];
            packages = [
              devToolchain
              llvm-mingw
              pkgs.pkg-config
              pkgs.just
            ];
            shellHook = ''
              echo "TractorBeam dev shell — cargo $(cargo --version)"
              echo "Cross hook target: i686-pc-windows-gnullvm (i686-w64-mingw32-clang from llvm-mingw)"
            '';
          };
        };
    in
    {
      packages = lib.genAttrs systems (system: (perSystem system).packages);

      devShells = lib.genAttrs systems (system: {
        default = (perSystem system).devShell;
      });

      # Apply on top of nixpkgs *with rust-overlay enabled*, e.g.:
      #   nixpkgs.overlays = [ inputs.rust-overlay.overlays.default self.overlays.default ];
      overlays.default = final: prev:
        let
          toolchain = final.rust-bin.stable."1.97.0".minimal.override {
            targets = [ "i686-pc-windows-gnullvm" ];
          };
          rustPlatform = final.makeRustPlatform {
            rustc = toolchain;
            cargo = toolchain;
          };
          llvm-mingw = final.callPackage ./nix/llvm-mingw.nix { };
          nativeHook = final.callPackage ./nix/native-hook.nix {
            inherit rustPlatform llvm-mingw;
          };
        in
        {
          inherit llvm-mingw;
          tractor-beam-native-hook = nativeHook;
          tractor-beam-relay = final.callPackage ./nix/relay.nix {
            inherit rustPlatform;
            gitHash = gitHash;
          };
          tractor-beam = final.callPackage ./nix/tractor-beam.nix {
            inherit rustPlatform nativeHook;
            gitHash = gitHash;
          };
        };

      nixosModules = {
        relay = { config, lib, pkgs, ... }: {
          imports = [ ./nix/modules/relay.nix ];
          # Default the service to this flake's build so the module works
          # without requiring the overlay to be added first.
          services.tractor-beam-relay.package =
            lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.tractor-beam-relay;
        };
        default = self.nixosModules.relay;
      };
    };
}
