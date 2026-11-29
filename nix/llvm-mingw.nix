# llvm-mingw cross toolchain used to build the 32-bit Windows proxy hook
# (`tractor_beam_native_hook.dll`).
#
# The Rust target `i686-pc-windows-gnullvm` links against LLVM's Windows
# unwinder and compiler-rt, which are not part of nixpkgs' plain mingw-w64
# package. Instead of reconstructing that runtime piecemeal we reuse the exact
# prebuilt toolchain the project's CI uses (see .github/workflows/check-code.yml)
# so the produced PE matches what release builds ship.
{ stdenv
, lib
, fetchurl
, autoPatchelfHook
, zlib
, libxml2
, ncurses
, xz
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "llvm-mingw";
  version = "20250319";

  src = fetchurl {
    url = "https://github.com/mstorsjo/llvm-mingw/releases/download/${finalAttrs.version}/llvm-mingw-${finalAttrs.version}-ucrt-ubuntu-20.04-x86_64.tar.xz";
    sha256 = "ab2a1489416fa82b3e85e88cb877053ee8a591993408caf076737d8de5ae72ca";
  };

  sourceRoot = "llvm-mingw-${finalAttrs.version}-ucrt-ubuntu-20.04-x86_64";

  nativeBuildInputs = [ autoPatchelfHook ];

  # Libraries the bundled LLVM/clang/lld binaries expect from a normal Linux
  # distribution. lldb is not needed to build the hook, so missing optional
  # lldb dependencies are tolerated.
  buildInputs = [ stdenv.cc.cc.lib zlib libxml2 ncurses xz ];
  autoPatchelfIgnoreMissingDeps = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r . $out/
    runHook postInstall
  '';

  # Never rewrite the bundled Windows PE/COFF artifacts, only the host tools.
  dontStrip = true;

  meta = {
    description = "LLVM-based mingw-w64 toolchain (Windows cross compiler)";
    homepage = "https://github.com/mstorsjo/llvm-mingw";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
  };
})
