{
  lib,
  nodes,
  service,
  ...
}:
{
  environment.etc.pair-server.text = "${service.config.greeting} server, clients: ${lib.concatStringsSep "," (lib.attrNames nodes.services.pair.roles.client.hosts)}";
}
