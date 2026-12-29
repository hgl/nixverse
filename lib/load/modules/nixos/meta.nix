{
  lib,
  config,
  ...
}:
let
  inherit (lib) mkOption types;
  systemSuffix = lib.last (lib.splitString "-" config.system);
in
{
  options = {
    os = mkOption {
      type = types.enum [
        "nixos"
        "darwin"
      ];
      readOnly = true;
      default =
        {
          darwin = "darwin";
          linux = "nixos";
        }
        .${systemSuffix} or (throw "Unsupported host system `${config.system}`");
    };
    channel = mkOption {
      type = types.addCheck types.nonEmptyStr (x: x != "any");
    };
    system = mkOption {
      type = types.nonEmptyStr;
    };
    deploy = {
      targetHost = mkOption {
        type = types.nullOr types.nonEmptyStr;
        default = null;
      };
      buildOnRemote = mkOption {
        type = types.bool;
        default = false;
      };
      useSubstitutes = mkOption {
        type = types.bool;
        default = true;
      };
      useRemoteSudo = mkOption {
        type = types.bool;
        default = false;
      };
      sshOpts = mkOption {
        type = types.listOf types.nonEmptyStr;
        default = [ ];
      };
      confirmTimeout = mkOption {
        type = types.ints.unsigned;
        default = 120;
      };
    };
    users = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, ... }:
          {
            options = {
              name = mkOption {
                type = types.nonEmptyStr;
                default = name;
              };
              enable = mkOption {
                type = types.bool;
                default = true;
              };
            };
          }
        )
      );
      default = { };
    };
    install = {
      targetHost = mkOption {
        type = types.nullOr types.nonEmptyStr;
        default = config.deploy.targetHost;
      };
      buildOnRemote = mkOption {
        type = types.bool;
        default = config.deploy.buildOnRemote;
      };
      useSubstitutes = mkOption {
        type = types.bool;
        default = config.deploy.useSubstitutes;
      };
      useRemoteSudo = mkOption {
        type = types.bool;
        default = config.deploy.useRemoteSudo;
      };
      sshOpts = mkOption {
        type = types.listOf types.nonEmptyStr;
        default = config.deploy.sshOpts;
      };
    };
  };
}
