# The TractorBeam desktop client (eframe/egui GUI + Linux injector).
#
# The Linux client is a GUI application. Its `eframe` backend uses OpenGL and
# it opens native file dialogs through `rfd` (GTK3), so it needs the usual
# X11/Wayland/GL/GTK stack. `wrapGAppsHook3` sets up the GTK/GDK/GIO runtime
# environment automatically.
{ lib
, rustPlatform
, nativeHook
, pkg-config
, wrapGAppsHook3
, libGL
, libxkbcommon
, wayland
, libx11
, libxcursor
, libxrandr
, libxi
, libxext
, libxcb
, gtk3
, fontconfig
, wqy_zenhei
, writeShellScriptBin
, gitHash ? null
, src ? ../.
}:

let
  workspace = lib.importTOML ../Cargo.toml;
  version = workspace.workspace.package.version;

  # On NixOS, Proton's 32-bit `wine-preloader` needs `/lib/ld-linux.so.2`, which
  # only exists inside the Steam FHS. `steam-run` provides it; on regular distros
  # the shim falls back to running Proton directly.
  protonRunner = writeShellScriptBin "tractor-beam-proton-runner" ''
    # Proton needs the 32-bit glibc loader. When the host does not provide it
    # (NixOS), use the Steam FHS via steam-run. Regular FHS distros run directly.
    steam_run=$(command -v steam-run 2>/dev/null || true)
    if [ -z "$steam_run" ] && [ -x /run/current-system/sw/bin/steam-run ]; then
      steam_run=/run/current-system/sw/bin/steam-run
    fi
    if [ ! -e /lib/ld-linux.so.2 ] && [ -n "$steam_run" ]; then
      exec "$steam_run" "$@"
    fi
    exec "$@"
  '';
in
rustPlatform.buildRustPackage {
  pname = "tractor-beam";
  inherit version;

  inherit src;
  cargoLock.lockFile = src + "/Cargo.lock";

  # Runtime hints for NixOS:
  #  * TRACTOR_BEAM_CJK_FONT gives the GUI a deterministic CJK font instead of
  #    relying on hardcoded /usr/share/fonts paths. Users can override it.
  #  * fontconfig on PATH so the `fc-match` fallback also works.
  #  * libGL is dlopen()ed by the eframe/glow backend, so keep it discoverable.
  #
  # `wrapGAppsHook3` only forwards `gappsWrapperArgs` (it ignores
  # `makeWrapperArgs`), so we disable its automatic wrapping and apply both the
  # gapps args and our own to every executable it would otherwise wrap.
  dontWrapGApps = true;

  nativeBuildInputs = [ pkg-config wrapGAppsHook3 ];

  buildInputs = [
    libGL
    libxkbcommon
    wayland
    libx11
    libxcursor
    libxrandr
    libxi
    libxext
    libxcb
    gtk3
    fontconfig
  ];

  # Build the GUI and the Linux injector it launches at runtime.
  cargoBuildFlags = [
    "-p" "tractor-beam-gui"
    "-p" "tractor-beam-isaac-injector"
  ];

  # Ship the pre-built 32-bit Windows hook next to the executables so the
  # injector finds it via its normal sidecar search (the executable directory).
  # Install it in `postFixup` (i.e. after the strip phase) so the PE artifact is
  # byte-identical to the standalone `tractor-beam-native-hook` output. Stripping
  # a PE DLL rewrites its header and external PDB reference for no benefit.
  postFixup = ''
    install -Dm644 ${nativeHook}/lib/tractor_beam_native_hook.dll \
      $out/bin/tractor_beam_native_hook.dll

    install -Dm755 ${protonRunner}/bin/tractor-beam-proton-runner \
      $out/bin/tractor-beam-proton-runner

    for prog in tractor-beam tractor-beam-isaac-injector; do
      wrapProgram "$out/bin/$prog" \
        "''${gappsWrapperArgs[@]}" \
        --set-default TRACTOR_BEAM_CJK_FONT "${wqy_zenhei}/share/fonts/truetype/wqy-zenhei.ttc" \
        --set-default TRACTOR_BEAM_PROTON_RUNNER "$out/bin/tractor-beam-proton-runner" \
        --prefix PATH : "${fontconfig}/bin" \
        --prefix LD_LIBRARY_PATH : "${libGL}/lib"
    done
  '';

  env = lib.optionalAttrs (gitHash != null) {
    TRACTOR_BEAM_GIT_HASH = gitHash;
  };

  doCheck = false;

  meta = {
    description = "TractorBeam desktop client (GUI + Linux injector)";
    inherit (workspace.workspace.package) license;
    mainProgram = "tractor-beam";
    platforms = [ "x86_64-linux" ];
  };
}
