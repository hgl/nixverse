{ lib, my, ... }:
{
  options.foo = lib.mkOption {
    type = lib.types.attrsOf lib.types.int;
    default = { };
  };
  config = {
    system = lib.mkDefault "x86_64-linux";
    channel = lib.mkOverride 1100 "unstable";
    deploy = {
      useSubstitutes = lib.mkDefault false;
      sshOpts = [ "Group0Opt=1" ];
      targetHost = lib.mkDefault "root@${my.node.name}.example";
    };
    foo = {
      group0 = 1;
    };
  };
}
