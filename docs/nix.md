# 使用 Nix / NixOS 构建与部署

仓库自带 `flake.nix`，无需在系统里安装 Rust 或 MinGW，即可在 Nix 环境里复现
出与 release 一致的产物。

## 前置条件

- 启用 Nix flakes（`experimental-features = nix-command flakes`）。
- `flake.nix` 已固定 `nixpkgs` 与 `rust-overlay`，`flake.lock` 负责锁定版本。

工具链说明：

- Rust 固定为 `1.97.0`（与 `rust-toolchain.toml` 一致），额外安装
  `i686-pc-windows-gnullvm` 目标，用于编译 32 位 Windows 代理 Hook。
- 该 Windows 目标需要 LLVM 的 Windows libunwind / compiler-rt，普通
  `mingw-w64` 不包含这些运行时，因此 `nix/llvm-mingw.nix` 复用了 CI 里同一个
  `llvm-mingw 20250319` 预编译工具链来链接。

## 构建产物

```sh
# 桌面客户端（GUI + Linux 注入器 + Windows winmm 代理 DLL）
nix build .#tractor-beam

# Relay 服务器
nix build .#tractor-beam-relay

# 只构建 32 位 Windows 代理 Hook（tractor_beam_native_hook.dll）
nix build .#tractor-beam-native-hook

# 直接运行 Relay
nix run .#tractor-beam-relay -- --help
```

`result/bin/` 下的内容：

- `tractor-beam`：GUI 主程序。
- `tractor-beam-isaac-injector`：Linux 注入器。
- `tractor_beam_native_hook.dll`：会被注入器部署为 Proton 前缀里的
  `winmm.dll` 的 32 位代理 DLL。

## 在 NixOS 上安装客户端

客户端是 GUI 程序，按普通桌面软件安装即可，不需要 systemd 服务：

```nix
# configuration.nix
{ inputs, pkgs, ... }:
{
  environment.systemPackages = [
    inputs.tractor-beam.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
```

或使用 Home Manager 的 `home.packages` 放入同一个包。

### 运行期适配（已内置）

- CJK 字体：包装器通过 `--set-default TRACTOR_BEAM_CJK_FONT` 指向
  `wqy-zenhei`，避免依赖原代码里写死的 `/usr/share/fonts/...`；用户可用
  同名环境变量覆盖。找不到时程序也会退回到 `fc-match`。
- 配置与日志：可执行文件位于只读的 `/nix/store` 时，客户端会把
  `config.toml` 和日志写到用户配置目录（通常是
  `~/.config/tractor-beam/`），而不是可执行文件旁边。便携版仍保持“配置放在
  可执行文件旁”的行为。
- OpenGL：`libGL`（libglvnd）已加入运行期库路径，供 `eframe`/`glow` 动态加载。
- GTK/文件对话框：由 `wrapGAppsHook3` 生成的 `GDK_PIXBUF_MODULE_FILE`、
  `GIO_EXTRA_MODULES`、`XDG_DATA_DIRS` 等环境保证。
- Proton 的 32 位加载器：Proton 会启动 32 位 `wine-preloader`，它需要
  `/lib/ld-linux.so.2`。NixOS 只在 Steam 的 FHS 环境中提供该加载器，因此
  客户端会通过 `TRACTOR_BEAM_PROTON_RUNNER` 指向一个 shim：当系统缺少该
  加载器且能找到 `steam-run` 时用它启动 Proton，否则直接启动（适用于普通
  发行版）。

> 在 NixOS 上请确保启用了 Steam，这样才有 `steam-run`：
>
> ```nix
> programs.steam.enable = true;
> ```

## 部署 Relay 服务器（NixOS 模块）

```nix
{
  imports = [ inputs.tractor-beam.nixosModules.relay ];

  services.tractor-beam-relay = {
    enable = true;
    # 默认监听 0.0.0.0:25910（UDP + TCP），并按端口自动放行防火墙。
    # 如需自定义，可覆盖 settings：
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

模块说明：

- `settings` 会与内置默认值合并后渲染为 TOML，无需手写配置文件。
- 也可以设置 `configFile = /path/to/relay.toml` 直接使用现成配置（此时忽略
  `settings`）。
- `udpPort` / `tcpPort` 同时用于默认监听地址与 `openFirewall`。
- 服务以专用系统用户运行，并启用了常规的 systemd 沙箱加固。

## 故障排查

### `Proton could not query override key: /lib/ld-linux.so.2: could not open`

这是 NixOS 上直接执行 Proton 时的典型错误：Proton 的 32 位
`wine-preloader` 需要 `/lib/ld-linux.so.2`，而 NixOS 默认只在 `steam-run` 的
FHS 环境里提供它。

检查 `steam-run` 是否可用：

```sh
command -v steam-run
```

若不存在，请启用 Steam（会同时提供 32 位运行时）：

```nix
programs.steam.enable = true;
```

客户端默认会设置 `TRACTOR_BEAM_PROTON_RUNNER` 指向自带的 shim，该 shim 在
PATH 中找到 `steam-run` 时使用它，否则直接启动 Proton。你也可以显式覆盖：

```sh
# 使用自定义的 FHS / 兼容层包装器
export TRACTOR_BEAM_PROTON_RUNNER=/path/to/run-in-steam-runtime

# 强制直接启动 Proton（例如普通 FHS 发行版）
export TRACTOR_BEAM_PROTON_RUNNER=
```

## Overlay

如果要在自己的 nixpkgs 实例里以属性方式使用这些包：

```nix
nixpkgs.overlays = [
  inputs.rust-overlay.overlays.default
  inputs.tractor-beam.overlays.default
];
# 之后可用 pkgs.tractor-beam、pkgs.tractor-beam-relay、
# pkgs.tractor-beam-native-hook
```

> overlay 依赖 `rust-overlay` 提供的 `rust-bin`，所以需要同时应用
> `rust-overlay.overlays.default`。

## 开发环境

```sh
nix develop
cargo build -p tractor-beam-gui
```

`devShell` 已包含 Rust 1.97.0、GUI 依赖、`pkg-config` 与 `llvm-mingw`，可直接
交叉编译 Windows Hook：

```sh
cargo build -p tractor-beam-native-hook --target i686-pc-windows-gnullvm
```
