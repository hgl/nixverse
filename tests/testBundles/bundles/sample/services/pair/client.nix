{ lib, my, ... }:
{
  environment.etc.pair-client.text = "client of ${lib.concatStringsSep "," (lib.attrNames my.service.nodes.server)}";
}
