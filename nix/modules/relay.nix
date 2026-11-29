{ config
, lib
, pkgs
, ...
}:

let
  cfg = config.services.tractor-beam-relay;

  tomlFormat = pkgs.formats.toml { };

  # Merge user overrides on top of the canonical defaults in deploy/relay.toml.
  # The bind addresses are derived from the port options so they stay in sync
  # with `openFirewall`.
  defaultSettings = lib.recursiveUpdate
    (removeAttrs (builtins.fromTOML (builtins.readFile ../../deploy/relay.toml)) [ "relay_server" ])
    {
      relay_server = {
        udp_bind = "0.0.0.0:${toString cfg.udpPort}";
        tcp_bind = "0.0.0.0:${toString cfg.tcpPort}";
      };
    };

  generatedConfig = tomlFormat.generate "tractor-beam-relay.toml"
    (lib.recursiveUpdate defaultSettings cfg.settings);

  configFile =
    if cfg.configFile != null then cfg.configFile else generatedConfig;
in
{
  options.services.tractor-beam-relay = {
    enable = lib.mkEnableOption "the TractorBeam relay server";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.tractor-beam-relay;
      defaultText = lib.literalExpression "pkgs.tractor-beam-relay";
      description = "The tractor-beam-relay package to run.";
    };

    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Path to a full relay TOML configuration. When set, `settings` is
        ignored and this file is passed directly to `--config`.
      '';
    };

    settings = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      description = ''
        Relay settings, merged on top of the built-in defaults and rendered to
        a TOML file. See `deploy/relay.toml` for the supported sections:
        `relay_server`, `admission`, `room_limits`, `traffic_limits`,
        `access_control` and `telemetry`.
      '';
      example = lib.literalExpression ''
        {
          admission.pow_difficulty_bits = 18;
          access_control.blocked_cidrs = [ "203.0.113.10/32" ];
          telemetry = {
            otlp_endpoint = "http://127.0.0.1:4317";
            service_instance_id = "relay-1";
          };
        }
      '';
    };

    udpPort = lib.mkOption {
      type = lib.types.port;
      default = 25910;
      description = "UDP port to listen on (used for the default bind address and the firewall).";
    };

    tcpPort = lib.mkOption {
      type = lib.types.port;
      default = 25910;
      description = "TCP port to listen on (used for the default bind address and the firewall).";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open the configured UDP/TCP ports in the NixOS firewall.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "tractor-beam-relay";
      description = "System user the relay runs as.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "tractor-beam-relay";
      description = "System group the relay runs as.";
    };

    logFormat = lib.mkOption {
      type = lib.types.enum [ "text" "json" ];
      default = "text";
      description = "Value of the LOG_FORMAT environment variable (text or json).";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.${cfg.group} = { };
    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.group;
      description = "TractorBeam relay service user";
    };

    systemd.services.tractor-beam-relay = {
      description = "TractorBeam relay server";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      environment.LOG_FORMAT = cfg.logFormat;

      serviceConfig = {
        ExecStart = "${cfg.package}/bin/tractor-beam-relay --config ${lib.escapeShellArg (toString configFile)}";
        User = cfg.user;
        Group = cfg.group;
        Restart = "on-failure";
        RestartSec = 2;
        AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadOnlyPaths = [ configFile ];
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK" ];
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
      };
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedUDPPorts = [ cfg.udpPort ];
      allowedTCPPorts = [ cfg.tcpPort ];
    };
  };
}
