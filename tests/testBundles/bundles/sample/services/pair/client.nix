{ lib, nodes, ... }:
{
  environment.etc.pair-client.text = "client of ${lib.concatStringsSep "," (lib.attrNames nodes.services.pair.roles.server.hosts)}";
}
