# Building and deploying with Nix / NixOS

The repository ships a `flake.nix`, so you can reproduce release-equivalent
artifacts without installing Rust or MinGW in your system.

## Prerequisites

- Nix with flakes enabled (`experimental-features = nix-command flakes`).
- `flake.nix` pins `nixpkgs` and `rust-overlay`; `flake.lock` locks them.

Toolchain notes:

- Rust is pinned to `1.97.0` (matching `rust-toolchain.toml`), with the
  `i686-pc-windows-gnullvm` target added for the 32-bit Windows proxy hook.
- That Windows target links against LLVM's Windows libunwind / compiler-rt,
  which plain `mingw-w64` does not provide. `nix/llvm-mingw.nix` therefore
  reuses the same prebuilt `llvm-mingw 20250319` toolchain the CI uses.

## Artifacts

```sh
# Desktop client (GUI + Linux injector + Windows winmm proxy DLL)
nix build .#tractor-beam

# Relay server
nix build .#tractor-beam-relay

# Just the 32-bit Windows hook (tractor_beam_native_hook.dll)
nix build .#tractor-beam-native-hook

# Run the relay directly
nix run .#tractor-beam-relay -- --help
```

`result/bin/` contains:

- `tractor-beam`: the GUI.
- `tractor-beam-isaac-injector`: the Linux injector.
- `tractor_beam_native_hook.dll`: the 32-bit proxy deployed into the Proton
  prefix as `winmm.dll`.

## Installing the client on NixOS

The client is a GUI application; install it like any other desktop app, no
systemd service required:

```nix
# configuration.nix
{ inputs, pkgs, ... }:
{
  environment.systemPackages = [
    inputs.tractor-beam.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
```

Or add the same package to `home.packages` with Home Manager.

### Runtime adaptations (built in)

- CJK font: the wrapper sets `--set-default TRACTOR_BEAM_CJK_FONT` to
  `wqy-zenhei`, so rendering no longer depends on the hardcoded
  `/usr/share/fonts/...` paths. Users can override the variable; the program
  also falls back to `fc-match`.
- Config and logs: when the executable lives on read-only `/nix/store`, the
  client writes `config.toml` and logs to the per-user config directory
  (usually `~/.config/tractor-beam/`) instead of next to the executable.
  Portable builds still keep files beside the executable.
- OpenGL: `libGL` (libglvnd) is added to the runtime library path for the
  `eframe`/`glow` backend, which `dlopen()`s it.
- GTK/file dialogs: `wrapGAppsHook3` provides `GDK_PIXBUF_MODULE_FILE`,
  `GIO_EXTRA_MODULES`, `XDG_DATA_DIRS`, etc.
- Proton's 32-bit loader: Proton starts a 32-bit `wine-preloader` that needs
  `/lib/ld-linux.so.2`. On NixOS that loader only exists inside Steam's FHS, so
  the client sets `TRACTOR_BEAM_PROTON_RUNNER` to a shim that launches Proton
  through `steam-run` when the loader is missing and `steam-run` is available,
  and runs Proton directly otherwise (useful on regular distributions).

> On NixOS make sure Steam is enabled so `steam-run` exists:
>
> ```nix
> programs.steam.enable = true;
> ```

## Deploying the relay (NixOS module)

```nix
{
  imports = [ inputs.tractor-beam.nixosModules.relay ];

  services.tractor-beam-relay = {
    enable = true;
    # Listens on 0.0.0.0:25910 (UDP + TCP) by default and opens the firewall.
    # Override settings as needed:
    settings = {
      admission.pow_difficulty_bits = 18;
      access_control.blocked_cidrs = [ "203.0.113.10/32" ];
      # telemetry = {
      #   otlp_endpoint = "http://127.0.0.1:4317";
      #   service_instance_id = "relay-1";
      # };
    };
  };
}
```

Module notes:

- `settings` is merged over the built-in defaults and rendered to TOML, so you
  do not hand-write a config file.
- You can instead set `configFile = /path/to/relay.toml` to use an existing
  config (in which case `settings` is ignored).
- `udpPort` / `tcpPort` drive both the default bind address and
  `openFirewall`.
- The service runs as a dedicated system user with standard systemd sandboxing.

## Troubleshooting

### `Proton could not query override key: /lib/ld-linux.so.2: could not open`

This is the typical NixOS failure when Proton is executed directly: its 32-bit
`wine-preloader` needs `/lib/ld-linux.so.2`, which NixOS only provides inside
the `steam-run` FHS environment.

Check whether `steam-run` is available:

```sh
command -v steam-run
```

If not, enable Steam (this also provides the 32-bit runtime):

```nix
programs.steam.enable = true;
```

The client sets `TRACTOR_BEAM_PROTON_RUNNER` to a bundled shim that uses
`steam-run` when it is on `PATH` and otherwise runs Proton directly. You can
also override it explicitly:

```sh
# Use a custom FHS / compatibility wrapper
export TRACTOR_BEAM_PROTON_RUNNER=/path/to/run-in-steam-runtime

# Force direct Proton invocation (e.g. a regular FHS distribution)
export TRACTOR_BEAM_PROTON_RUNNER=
```

## Overlay

To consume the packages as attributes in your own nixpkgs instance:

```nix
nixpkgs.overlays = [
  inputs.rust-overlay.overlays.default
  inputs.tractor-beam.overlays.default
];
# then: pkgs.tractor-beam, pkgs.tractor-beam-relay,
#       pkgs.tractor-beam-native-hook
```

> The overlay relies on `rust-bin` from `rust-overlay`, so apply
> `rust-overlay.overlays.default` as well.

## Development shell

```sh
nix develop
cargo build -p tractor-beam-gui
```

The `devShell` includes Rust 1.97.0, the GUI dependencies, `pkg-config` and
`llvm-mingw`, so you can cross-compile the Windows hook directly:

```sh
cargo build -p tractor-beam-native-hook --target i686-pc-windows-gnullvm
```
