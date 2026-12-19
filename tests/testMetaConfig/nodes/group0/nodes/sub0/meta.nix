{ lib, ... }:
{
  channel = lib.mkDefault "sub-channel";
  deploy.sshOpts = [ "Sub0Opt=1" ];
}
