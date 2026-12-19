{ lib, ... }:
{
  system = "aarch64-darwin";
  channel = "foo";
  deploy.sshOpts = lib.mkForce [ "OnlyThis=1" ];
  foo = lib.mkForce {
    groupNode0priv = 1;
  };
}
